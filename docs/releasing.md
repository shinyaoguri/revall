# リリース

[release.yml](../.github/workflows/release.yml) を手で起動すると、`main` の内容に版を付け、署名・公証したアプリを [Release](https://github.com/shinyaoguri/revall/releases) に置きます。使っている人のアプリには、[Sparkle](https://sparkle-project.org) で更新が届きます。

## 流れ

1. PRごとに、CIがビルド・テスト・起動を確かめる
2. 見た目、操作感、Apple Intelligenceや音声の精度など、CIで確かめられない部分は、マージの前に手元のMacで確かめる
3. リリースの直前に、`main` の最新を手元で動かす

   ```sh
   git fetch && git switch --detach origin/main && ./scripts/build-app.sh && open build/Revall.app
   ```

4. リリースを起動する

   ```sh
   gh workflow run release.yml --repo shinyaoguri/revall --ref main
   ```

ワークフローは、テストをやり直し、組み立て・署名・起動の確認・公証を行ってから、最後にタグとReleaseを作ります。途中で失敗したら何も残らないので、原因を直してもう一度起動します。

落ち着いて週1回の自動に切り替えるときは、`release.yml` の `on:` に `schedule` を足します。前の版から見える変更が無ければ、起動しても何も出しません。

## 版とノート

版の正本は `vX.Y.Z` のタグです。`Resources/Info.plist` の版は `0.0.0` に固定し、組み立てるときに書き込みます。次の版とノートは、前のタグより後のコミットの題から決めます。

| 題 | 1.0未満 | 1.0以上 |
|---|---|---|
| 破壊的変更 (`feat!:` など) | 0.X.0 | X.0.0 |
| `feat:` | 0.X.0 | 1.X.0 |
| `fix:`・`perf:` | 最後の桁 | 最後の桁 |
| そのほか | 出さない | 出さない |

最初の版は `v0.1.0` です。次の版とノートは、手元でも確かめられます。

```sh
git fetch --tags
./scripts/release.sh next-version
./scripts/release.sh notes v0.1.0
```

## 更新の仕組み

- アプリは1日1回、Releaseに添えた `appcast.xml` を読み、新しい版を裏でダウンロードして検証しておく。準備ができたら帯で知らせ、押すと入れ替えて再起動する。押さなければ、次に終了したときに入れ替える
- 受け取るのは、Developer IDの署名と、更新用の鍵 (EdDSA) の署名を確かめられたものだけ
- 手元で組み立てたもの (版が `0.0.0`) は、更新を確かめない。リリースした版に置き換わらないようにするため
- 版は大きい方へしか進まない。壊れた版を出したら、直した版を出す。Releaseを消しても、更新した人は前の版に戻らない
- 最初の版だけは、Releaseのzipから人が入れる

## 鍵の登録

鍵は、`main` からだけ使えるenvironment `release` に置きます。登録するのは1度だけです。値はコミットにもチャットにも書きません。

| secret | 中身 | budget-bridgeのものを使えるか |
|---|---|---|
| `DEVELOPER_ID_P12` | 署名の証明書 | 使える。同じ証明書を書き出し直す |
| `DEVELOPER_ID_P12_PASSWORD` | 書き出すときに付けるパスワード | 書き出すたびに決める |
| `NOTARY_KEY` | 公証のAPIキー (`.p8`) | 新しく作る。漏れたときに、revallの分だけ止められる |
| `NOTARY_KEY_ID` | そのキーのID | 新しいキーのもの |
| `NOTARY_ISSUER_ID` | 発行者のID | 使える |
| `SPARKLE_PRIVATE_KEY` | 更新用の秘密鍵 | 使える。Sparkleは、アプリが何個でも鍵は1つでよいとしている |

GitHubに登録した値は読み出せないので、budget-bridgeから写すことはできません。手元のMacにあるものから登録します。

### 1. 置き場所を作る

```sh
gh api -X PUT repos/shinyaoguri/revall/environments/release \
  -F 'deployment_branch_policy[protected_branches]=false' \
  -F 'deployment_branch_policy[custom_branch_policies]=true'
gh api -X POST repos/shinyaoguri/revall/environments/release/deployment-branch-policies -f name=main
```

以降は、revallのフォルダで実行します。値の入力を求めるコマンドは、次の行を値として読まないように、1つずつ貼り付けます。

### 2. 署名の証明書

1. 「キーチェーンアクセス」の「自分の証明書」で `Developer ID Application` を選び、パスワードを付けて、revallのフォルダに `certificate.p12` として書き出す
2. 登録する。2つ目は、付けたパスワードの入力を求められる

   ```sh
   base64 -i certificate.p12 | gh secret set DEVELOPER_ID_P12 --env release
   ```

   ```sh
   gh secret set DEVELOPER_ID_P12_PASSWORD --env release
   ```

3. 書き出したファイルを消す

   ```sh
   rm certificate.p12
   ```

### 3. 公証のAPIキー

1. [App Store Connect](https://appstoreconnect.apple.com/access/integrations/api) の「チームキー」で、役割がDeveloperのキーを作る。`.p8` は1度しかダウンロードできない。budget-bridgeのキーは、使っているので消さない
2. 登録する。キーIDとIssuer IDは同じ画面にあり、入力を求められる

   ```sh
   gh secret set NOTARY_KEY --env release < ~/Downloads/AuthKey_XXXXXXXXXX.p8
   ```

   ```sh
   gh secret set NOTARY_KEY_ID --env release
   ```

   ```sh
   gh secret set NOTARY_ISSUER_ID --env release
   ```

3. `.p8` の控えをパスワード管理アプリに入れ、ファイルを消す

### 4. 更新用の鍵

`Resources/Info.plist` の `SUPublicEDKey` には、budget-bridgeと同じ公開鍵を入れてあります。

1. ログインキーチェーンにある鍵の公開鍵を出し、`Info.plist` と同じかを確かめる

   ```sh
   swift package resolve
   .build/artifacts/sparkle/Sparkle/bin/generate_keys -p
   plutil -extract SUPublicEDKey raw Resources/Info.plist
   ```

2. 同じなら、秘密鍵を書き出して登録し、ファイルを消す

   ```sh
   .build/artifacts/sparkle/Sparkle/bin/generate_keys -x sparkle-private.key
   gh secret set SPARKLE_PRIVATE_KEY --env release < sparkle-private.key
   rm sparkle-private.key
   ```

鍵が見つからないか、違う公開鍵が出たときは、budget-bridgeの鍵を作ったMacで行うか、パスワード管理アプリの控えを登録します。

どちらも無ければ、`generate_keys` を引数なしで実行し、表示された公開鍵を `SUPublicEDKey` に書きます。最初の版を出した後に替えるときは、**証明書と更新用の鍵を同じ版で替えない**でください。両方が変わると、前の版は更新を受け取りません。

### 5. 揃ったか確かめる

```sh
gh secret list --env release
```

6つの名前が出れば揃っています。

## 失敗したとき

| 失敗した所 | 見る所 |
|---|---|
| 鍵が揃っているか確かめる | 足りないsecretsの名前が出る |
| 署名の証明書を一時的なキーチェーンに入れる | `.p12` のパスワードの違いか、証明書の期限切れ |
| 組み立て・署名・公証 | 公証が断られたときは、Appleの返した理由がログに出る。Appleの規約が更新され、同意を待っていることもある |
| ノートと更新情報を作る | `SPARKLE_PRIVATE_KEY` と `SUPublicEDKey` が対になっていない |

## クラッシュの記録を調べる

Releaseに添えた `Revall-X.Y.Z.dSYM.zip` を使うと、受け取ったクラッシュの記録 (`.ips`) から、落ちた行を調べられます。同じソースから組み立て直しても代わりになりません。手順は[budget-bridgeのもの](https://github.com/shinyaoguri/budget-bridge/blob/main/docs/releasing.md#クラッシュの記録を調べる)と同じで、名前を `Revall` に読み替えます。
