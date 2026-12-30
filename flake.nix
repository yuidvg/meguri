{
  description = "meguri: 購入調査の決まった作業を受け持つ engine と、その画面（CLI・Web）";

  # CI（.github/workflows/cache.yml）が main をビルドして置くキャッシュ。使う側の手順は README の「キャッシュを使う」
  nixConfig = {
    extra-substituters = [ "https://meguri.cachix.org" ];
    extra-trusted-public-keys = [ "meguri.cachix.org-1:POuG+8PtwL8jl33h8o645dGOBU1g17w7iGa9EL1nid0=" ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
    haskell-flake.url = "github:srid/haskell-flake";
  };

  outputs =
    inputs@{ self, flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
      imports = [ inputs.haskell-flake.flakeModule ];

      perSystem =
        {
          self',
          pkgs,
          lib,
          withCurl,
          ...
        }:
        {
          haskellProjects.default = {
            # ビルドに要るファイルだけを見る（docs などの変更で作り直さない）
            projectRoot = builtins.toString (
              lib.fileset.toSource {
                root = ./.;
                fileset = lib.fileset.unions [
                  ./cabal.project
                  ./engine
                  ./cli
                  (lib.fileset.difference ./web ./web/frontend)
                ];
              }
            );
            # curl-impersonate：カタログでブラウザの指紋の決まりを立てた販路の取得（MEGURI_IMPERSONATE_BIN・PATH からも選べる）
            devShell.tools = hp: {
              inherit (hp) cabal-install haskell-language-server;
              curl-impersonate = pkgs.curl-impersonate;
              # 画面（web/frontend）のビルドと、依存の固定（elm2nix）
              inherit (pkgs.elmPackages) elm elm-format;
              inherit (pkgs) elm2nix sops age;
            };
          };

          # 実行ファイルに、Chrome の指紋で取得する curl-impersonate を同じ bin に添える。
          # 取得は MEGURI_IMPERSONATE_BIN → PATH → 実行ファイルと同じ場所の順で選ぶ。
          # 実行ファイルを symlink のままにすると、実行時の自分の場所が先のパッケージの bin に
          # 飛んで、その横の curl_chrome136 が見つからなくなる。中身をここに置く
          _module.args.withCurl =
            name: exe: package: extra:
            pkgs.symlinkJoin {
              inherit name;
              paths = [
                (pkgs.haskell.lib.justStaticExecutables package)
                pkgs.curl-impersonate
              ];
              postBuild = ''
                target=$(readlink "$out/bin/${exe}")
                rm "$out/bin/${exe}"
                cp "$target" "$out/bin/${exe}"
                chmod +x "$out/bin/${exe}"
                ${extra}
              '';
            };

          # CLI
          packages.default = withCurl "meguri" "meguri" self'.packages.meguri-cli "";

          # 画面（Elm）。依存は elm2nix で固定したもの（web/frontend/elm-srcs.nix・registry.dat）
          packages.web-frontend = pkgs.stdenv.mkDerivation {
            name = "meguri-web-frontend";
            src = ./web/frontend;
            nativeBuildInputs = [ pkgs.elmPackages.elm ];
            configurePhase = pkgs.elmPackages.fetchElmDeps {
              elmPackages = import ./web/frontend/elm-srcs.nix;
              elmVersion = pkgs.elmPackages.elm.version;
              registryDat = ./web/frontend/registry.dat;
            };
            buildPhase = "elm make src/Main.elm --optimize --output=main.js";
            installPhase = ''
              mkdir -p $out
              cp main.js static/* $out/
            '';
          };

          # Web：bin/meguri-web（と curl-impersonate）＋ static/（画面）。実行ファイルは、隣の ../static を画面として出す
          packages.web = withCurl "meguri-web" "meguri-web" self'.packages.meguri-web ''
            rm -f "$out/bin/meguri-web-codegen"
            ln -s ${self'.packages.web-frontend} "$out/static"
          '';
          apps.web = {
            type = "app";
            program = "${self'.packages.web}/bin/meguri-web";
          };

          # API の型（web/src/Meguri/Web/Types.hs・Api.hs）から、Elm の型とクライアントを作り直す。リポジトリの直下で走らせる
          apps.codegen = {
            type = "app";
            program = "${self'.packages.meguri-web}/bin/meguri-web-codegen";
          };

          # 秘密鍵は端末に置く。復号は Nix のビルド時には行わない。
          apps.set-token = {
            type = "app";
            program = lib.getExe (pkgs.writeShellApplication {
              name = "meguri-set-token";
              runtimeInputs = [ pkgs.sops pkgs.jq ];
              text = ''
                file=secrets/cloudflare.enc.yaml
                test -f "$file" || { echo "meguri のルートで実行してください" >&2; exit 1; }
                IFS= read -r -s -p 'Workers CI token: ' token
                echo >&2
                [[ "$token" =~ ^[a-zA-Z0-9_-]+$ ]] || { echo "トークンの形式を確認してください" >&2; exit 1; }
                printf '%s' "$token" | jq -Rs . | sops set --value-stdin "$file" '["api_token"]'
              '';
            });
          };
          apps.logs = {
            type = "app";
            program = lib.getExe (pkgs.writeShellApplication {
              name = "meguri-logs";
              runtimeInputs = [ pkgs.sops pkgs.nodejs_24 ];
              text = ''
                exec node ${./cloudflare/logs.mjs} "$@"
              '';
            });
          };

          apps.default = {
            type = "app";
            program = "${self'.packages.default}/bin/meguri";
          };

          # 実際のサイトに当てて診断し、結果（Health.hs と channels.md）が変わっていたらコミットして push する。
          # ネットワークに出るので check には入れない。リポジトリの直下で、手で走らせる。git は使う人のものを使う
          apps.refresh = {
            type = "app";
            program = lib.getExe (
              pkgs.writeShellApplication {
                name = "meguri-refresh";
                runtimeInputs = [ self'.packages.default ];
                text = ''
                  files=(engine/src/Meguri/Catalog/Health.hs docs/channels.md)
                  if [ ! -f cabal.project ] || [ ! -f "''${files[0]}" ]; then
                    echo "meguri-refresh: meguri のリポジトリの直下で走らせる" >&2
                    exit 2
                  fi
                  meguri check --write
                  if git diff --quiet -- "''${files[@]}"; then
                    echo "meguri-refresh: 診断の記録は変わらなかった" >&2
                    exit 0
                  fi
                  git commit -m "診断（$(date +%F)）：meguri check --write の結果" -- "''${files[@]}"
                  git push
                '';
              }
            );
          };

          # テストは、パッケージのビルドの中で走る
          checks.tests = self'.packages.meguri-engine;
          checks.web = self'.packages.web;

          # Api/Generated.elm が、API の型から作ったものと同じか
          checks.codegen =
            pkgs.runCommand "meguri-web-codegen-fresh" { nativeBuildInputs = [ self'.packages.meguri-web ]; }
              ''
                meguri-web-codegen generated
                diff -u ${./web/frontend/src/Api/Generated.elm} generated/Api/Generated.elm \
                  || { echo "web/frontend/src/Api/Generated.elm が古い。nix run .#codegen で作り直す"; exit 1; }
                diff -u ${./web/frontend/src/Api/channels.json} generated/Api/channels.json \
                  || { echo "Workers の販路が古い。nix run .#codegen で作り直す"; exit 1; }
                touch $out
              '';

          checks.channels-md =
            pkgs.runCommand "meguri-channels-md-fresh" { nativeBuildInputs = [ self'.packages.default ]; }
              ''
                meguri sites --format md > generated.md
                diff -u ${./docs/channels.md} generated.md \
                  || { echo "docs/channels.md が古い。meguri sites --format md > docs/channels.md で作り直す"; exit 1; }
                touch $out
              '';
        };
    };
}
