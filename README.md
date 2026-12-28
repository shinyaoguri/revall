# revall

大量のPDFレポートをまとめて調べ、同じ指摘を一度に付けるための、教員向けのmacOSアプリです。

開発中です。いまは画面の骨組みと部品だけがあり、見本のデータを表示します。PDFの読み込みや検索はまだできません。

## 動かし方

macOS 26以上と、Swift 6.2以上が必要です。

```sh
./scripts/build-app.sh && open build/Revall.app
```

変更したら `./scripts/check.sh` で整形・ビルド・テストを確かめます。

画面の作り方は[デザインシステム](docs/design-system.md)にあります。
