# meguri を Cloudflare Workers Free で使う

ブラウザ版の検索エンジンと Web API を TypeScript で実装した。画面は既存の Elm を使う。運用に必要なものは Cloudflare の Workers、SQLite 版 Durable Objects、Workers AI。自宅サーバー、コンテナ、OpenRouter のキー、独自ドメインは不要。

## 初回の設定

1. [Cloudflare ダッシュボード](https://dash.cloudflare.com/) で Workers Free のアカウントを選ぶ。**Workers & Pages → Create application → GitHub** から、GitHub の `yuidvg/meguri` を選ぶ。初回はリポジトリへのアクセスを許可する。
2. 下の設定を入力して **Deploy**。既存の Worker に接続するときは **Settings → Builds → Connect** から同じ設定を使う。
3. デプロイが成功したら、Worker の Overview に表示される HTTPS の `workers.dev` URL を開く。例として「WH-1000XM5 中古 3万円以下」を検索し、終了後に「保存」→「保存した（開く）」で再表示できるか確かめる。この操作では実際に販路へアクセスする。

| Workers Builds の項目 | 値 |
|---|---|
| Worker name | `meguri` |
| Production branch / Git branch | `main` |
| Root directory | `/`（リポジトリのルート） |
| Build command | `npm run build && npm test` |
| Deploy command | `npx wrangler deploy` |
| 非本番ブランチのビルド | オフを推奨 |

[Git 連携](https://developers.cloudflare.com/workers/ci-cd/builds/)と[ビルド設定](https://developers.cloudflare.com/workers/ci-cd/builds/configuration/)に従い、対象ブランチへの push で再デプロイされる。Node.js は `.node-version` で 24 を指定している。静的ファイル、AI のバインディングと SQLite 用の初回マイグレーションは [wrangler.jsonc](../wrangler.jsonc) にある。D1 や KV の手動作成は不要。

画面と API はパスワードなしで公開される。URL を知っている人は誰でも検索でき、保存済みの結果を閲覧・削除できる。検索と AI の利用枠は全員で共有する。

### ビルドで package.json が見つからないとき

`ENOENT /opt/buildhome/repo/package.json` が出たら、**Deployments → View Build History** で失敗したビルドのブランチとコミットを確認する。旧 `master` には Workers 版が入っていない。

**Settings → Build** で接続先を `yuidvg/meguri`、[Branch control](https://developers.cloudflare.com/workers/ci-cd/builds/build-branches/) の Production branch を `main` に合わせる。[package.json](../package.json) はリポジトリ直下にあるため、Root directory は `/` のままでよい。保存後、`main` への次の push で新しいビルドが始まる。

## 無料枠と検索範囲

- [Workers Free](https://developers.cloudflare.com/workers/platform/limits/) は1日10万リクエスト。[Durable Objects Free](https://developers.cloudflare.com/durable-objects/platform/pricing/) は別枠で1日10万リクエスト、13,000 GB秒などの上限がある。1回の検索で複数の販路に問い合わせるため、検索回数とは一致しない。Free で枠を使い切ると、該当の処理が失敗することがある。既に Paid のアカウントでは無料枠超過分に課金され得る。
- [Workers AI](https://developers.cloudflare.com/workers-ai/platform/pricing/) の無料枠は1日10,000 Neurons。検索文の解釈と候補の比較に使う。検索文と、比較対象の最大40件の商品名・価格・状態などがモデルに渡る。AI が利用できない場合も、語と明示された新品・中古・価格条件で検索できる。結論は表示しない。
- 販路は [Catalog.hs](../engine/src/Meguri/Catalog.hs) を共有する。検索 URL がある販路へ Workers の fetch でアクセスする。検索語は販売サイトに送られ、商品画像やアイコンは利用者のブラウザから取得する。サイト側の制限により、手元で読めたサイトでも Cloudflare からは開けない場合がある。Cookie ファイル、curl-impersonate、プロキシ、都道府県を指定した送料の問い合わせは使わない。転送先は自動でたどらない。
- 同一ホストへのアクセスは1本ずつ、取得終了から次の取得まで2秒以上空ける。1ページ4 MiB・12秒、全体60秒を目安とし、一覧のあと販路と新品・中古の組ごとに安い順に最大3件を再確認する。ブロックや時間切れはほかの結果と分けて返す。
- 空箱・交換用部品などの除外には商品名の語を使う。jev による同一機種・容量の判定は行わない。チェックを外すとこの除外を止められる。
- 保存ボタンを押した結果だけを SQLite に保存する。1回4 MiB、3,000候補、全体で500件・900 MiBまで。過去の検索結果を新しい検索のキャッシュには使わない。手元の Haskell 版の保存フォルダとは独立している。

## 開発と検証

リポジトリのルートで実行する。

```sh
npm ci
npm run build
npm test
npx wrangler deploy --dry-run
```

- `cloudflare/worker.ts` はリクエストの振り分けと静的配信を受け持ち、検索や保存をまとめる `Meguri` と、ホストごとの取得・解析を受け持つ `Site` を Durable Objects として定義する。初回のビルドでは Elm の依存関係も取得する。配信するファイルは `cloudflare/build.mjs` で指定した4つだけ。
- `npm test` は販売サイトや実際の AI を呼ばない。既存のエンジン用の入力例と期待値から、Web に関係する一覧・個別ページをすべて照合する。商品名、価格、送料、在庫、入札、画像、購入の入口、確認済みかなどが対象。CLI 専用のリコールや各値の取得元の詳細は含まない。Miniflare ではパスワードなしでの画面表示、検索の途中結果、保存・削除を検証する。
- 販路を変えるときは `engine/src/Meguri/Catalog.hs` を編集し、従来のカタログ更新に加えて `nix run .#codegen` で `web/frontend/src/Api/channels.json` を再生成する。生成ファイルは直接編集しない。Nix の `checks.codegen` が差分を検出する。
- 手元で試すには `npm run dev` を実行する。実際に検索すると販売サイトに接続し、Workers AI を使う場合はアカウントの枠を消費する。

## SOPS でビルドログ用トークンを管理する

手元で [Workers Builds のログ](https://developers.cloudflare.com/api/builds/methods/logs/) を読むための任意の設定。Cloudflare のデプロイや通常のテストでは復号しない。GitHub と Cloudflare に age の秘密鍵を登録する必要はない。

- `.sops.yaml` に age の公開鍵、`wrangler.jsonc` にアカウント ID を記録する。ログ取得にも同じ ID を使う。`secrets/cloudflare.enc.yaml` に meguri の Worker タグ・登録後の API トークンを暗号化して保存する。秘密鍵はリポジトリの外で保管し、別途安全にバックアップする。
- この Mac では `SOPS_AGE_KEY_FILE` が既存の鍵を指している。別の端末でも復号するには、対応する鍵を設定するか、既存の鍵を使える端末で受取人を追加し、`sops updatekeys secrets/cloudflare.enc.yaml` を実行する。
- [My Profile → API Tokens](https://dash.cloudflare.com/profile/api-tokens) でユーザー所有のトークンを作成する。権限は Account → Workers Builds Configuration → Read（API 上の `Workers CI Read`）、対象は meguri のアカウントだけにする。[Workers Builds API の仕様](https://developers.cloudflare.com/workers/ci-cd/builds/api-reference/#create-an-api-token) により、アカウント所有のトークンでは権限があっても 401（12006）になる。リポジトリのルートで以下を実行する。

```sh
nix run .#set-token
nix run .#logs
```

1つ目のコマンドの入力欄にトークンを貼り付けて Enter を押す。入力は表示されない。2つ目は最新ビルドを取得する。特定のビルドは `nix run .#logs -- <ビルドUUID>` で指定できる。ログには機密情報が含まれることがあるため、共有前に確認する。

登録・更新後は `git diff -- secrets/cloudflare.enc.yaml` で各値が `ENC[...]` になっていることを確認し、暗号化済みのファイルだけをコミットする。公開された暗号文は履歴に残る。秘密鍵の流出時は Cloudflare でトークンを失効させ、新しい鍵とトークンで再登録する。
