{
  description = "meguri: 購入調査の決まった作業を受け持つ CLI";

  # CI（.github/workflows/cache.yml）が master をビルドして置くキャッシュ。使う側の手順は README の「キャッシュを使う」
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
          ...
        }:
        {
          haskellProjects.default = {
            # ビルドに要るファイルだけを見る（docs などの変更で作り直さない）
            projectRoot = builtins.toString (
              lib.fileset.toSource {
                root = ./.;
                fileset = lib.fileset.unions [
                  ./app
                  ./src
                  ./test
                  ./meguri.cabal
                ];
              }
            );
            # curl-impersonate：カタログでブラウザの指紋の決まりを立てた販路の取得（MEGURI_IMPERSONATE_BIN・PATH からも選べる）
            devShell.tools = hp: {
              inherit (hp) cabal-install haskell-language-server;
              curl-impersonate = pkgs.curl-impersonate;
            };
          };

          # 実行ファイルに、Chrome の指紋で取得する curl-impersonate を同じ bin に添える。
          # 取得は MEGURI_IMPERSONATE_BIN → PATH → 実行ファイルと同じ場所の順で選ぶ
          packages.default = pkgs.symlinkJoin {
            name = "meguri";
            paths = [
              (pkgs.haskell.lib.justStaticExecutables self'.packages.meguri)
              pkgs.curl-impersonate
            ];
            # meguri を symlink のままにすると、実行時の自分の場所が先のパッケージの bin に
            # 飛んで、その横の curl_chrome136 が見つからなくなる。中身をここに置く
            postBuild = ''
              target=$(readlink "$out/bin/meguri")
              rm "$out/bin/meguri"
              cp "$target" "$out/bin/meguri"
              chmod +x "$out/bin/meguri"
            '';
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
                  files=(src/Meguri/Catalog/Health.hs docs/channels.md)
                  if [ ! -f meguri.cabal ] || [ ! -f "''${files[0]}" ]; then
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
          checks.tests = self'.packages.meguri;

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
