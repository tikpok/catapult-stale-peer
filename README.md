# Catapult 1.0.3.11 接続候補の入れ替わりへの対処

**tikpok + Codex**

**非公式コミュニティパッチ r1 ｜ 2026年12月29日 ｜ Linux amd64**

[English](README.en.md) ・ [変更内容とテスト](RELEASE.md) ・ [ソース差分](patches/stale-peer.patch)

## GitHubから利用する場合

このリポジトリのコードは [LGPL-3.0-or-later](LICENSE) です。[GPLv3本文](licenses/COPYING)と[上流の著作権表示・変更日・検証範囲](RELEASE.md)を確認してください。2026年12月22日にCatapultの接続管理を変更した非公式の派生パッチです。

Gitで取得した場合は、このディレクトリで内容を確認し、次の2つのチェックを実行します。リリース用のtar.gzを別途展開する必要はありません。手順1の展開コマンドは飛ばし、同じシェルで `KIT` と `BOOT` の設定から進んでください。

```bash
sha256sum -c SHA256SUMS &&
python3 -B tests/test_bootstrap.py
```

GitHub Releasesに添付するr1のtar.gzは配布専用です。このリポジトリにはGit用設定、ルートのライセンス、追加説明とその分のチェックサムが含まれます。ソース差分とスクリプトは共通です。

## 対象を判断する

接続を試みている間にピアが削除または置換されると、古い結果の記録時に `cannot provision connection state for unknown node` が発生し、定期的な接続補充が途切れる場合があります。このパッチは、現在のホストと公開鍵の組に一致しなくなった結果だけを無視します。同じ一括処理に含まれる他のピアの結果は反映されます。

- 調査の目安は、上記の例外の後に `TASKS` が減り、`FIN WRITERS` が継続的に0になり、確定証明の保存が止まることです。例外単独や一度のカウンター値だけで判断しないでください。正常稼働中のノードに一律適用する必要はありません。
- 通常の接続入れ替え、同じグローバルIPからの別サービスによる切断、待機中のEOF検知、証明や投票の判定は対象外です。同期の即時回復は保証しません。
- 対応するのは `symbolplatform/symbol-server:gcc-1.0.3.11` の指定イメージ、Linux x86-64、Skylake向け命令を実行できるCPUです。ARM、別バージョン、独自イメージは自動切り替え対象外です。新しい公式版からのダウングレードは避けてください。

## 1. 入手と事前確認

配布ファイルと同じ場所で以下を実行します。発行者の信頼できる経路で得たSHA-256とも照合してください。同梱のハッシュだけでは発行者の確認はできません。展開先には空の作業場所を使い、内容を確認してから実行します。

```bash
sha256sum -c catapult-stale-peer-1.0.3.11-r1.tar.gz.sha256 &&
tar -xzf catapult-stale-peer-1.0.3.11-r1.tar.gz &&
cd catapult-stale-peer-1.0.3.11-r1 &&
sha256sum -c SHA256SUMS
```

以下では同じシェルを使用します。最初の行の後、2行目には実際のBootstrap作業ディレクトリを指定します。対象は `target/docker/docker-compose.yml` の `services.node` です。

```bash
KIT="$PWD"
BOOT="$HOME/platform"
cd "$BOOT" && python3 "$KIT/bootstrap.py" plan
```

`plan` は稼働中の公式node、Composeプロジェクトと設定差分を確認します。適用前の公式版と同じ環境で実行してください。Bootstrap 1.1.14の標準的な単一Composeファイルを想定しています。複数ファイル構成、別のサービス名、独自のpull設定、既存の環境変数によるプロジェクト指定などで中断したら、そのまま適用を進めないでください。

## 2. ビルドして試す

Docker Engine、Compose v2、Git、Bash、curl、GNU tar、GNU coreutils、cmp、Python 3.9以上を使います。ローカルLinuxのDockerデーモンに接続できる一般ユーザーで実行してください。Docker権限を使うスクリプトを事前にレビューしてください。

ビルダーとベースのイメージは展開後合計約14 GBです。別途ソース・ビルド・Dockerの作業領域が必要です。検証機はRAM 32 GiBで、ビルドコンテナのメモリ上限は16 GiBです。負荷が心配な場合は別の互換機でビルドし、下記の手順で転送できます。

```bash
cd "$KIT" && JOBS=4 ./build.sh
```

- `JOBS` は1〜8、既定4。GitHubとDocker Hubからソースと依存物を取得し、固定したコミットとハッシュを照合します。コンパイル・テスト時のコンテナはネットワーク無効です。既存の同名タグは上書きしません。
- 成功時に `Verified image` とローカルのイメージIDが表示されます。ビルドログは `work.*/build.log`、テスト結果は `work.*/build/gcc16/results/`、イメージ検査は `work.*/reports/gcc16/` にあります。エラー時は適用せずログを確認してください。
- 検証用の入力を手元に持つ場合は、`SYMBOL_REPO=file:///絶対パス/公式Gitリポジトリ` と `OPENSSL_TAR=/絶対パス/openssl-4.0.3.tar.gz` を環境変数で指定できます。公式タグを含む信頼済みのリポジトリを使用します。

別の管理下のホストへ転送する場合は、ビルド機で次を実行します。同一機なら不要です。

```bash
IMAGE=catapult-community/server:gcc-1.0.3.11-stale-peer-c1786bfc
docker image save -o catapult-r1.tar "$IMAGE" &&
sha256sum catapult-r1.tar > catapult-r1.tar.sha256 &&
docker image inspect -f '{{.Id}}' "$IMAGE"
```

対象機にはこのキットと上記のtar・照合ファイルを転送します。既存の同名タグがないことを確認し、対象機で `sha256sum -c catapult-r1.tar.sha256 && docker image load -i catapult-r1.tar` を実行します。ビルド機と同じ `IMAGE` を指定してIDを照合してください。公開配布用の成果物はソースキットです。再ビルドごとのイメージIDは異なることがあります。

## 3. テスト用プロジェクトで切り替えを試す

```bash
cd "$KIT" && ./tests/check-runtime.sh && ./tests/compose-test.sh
```

最初のコマンドで実行ファイル4個と共有ライブラリ43個のSHA-256を参照版と照合します。差が出たら適用を保留して原因を調べてください。次のCompose試験には公式タグとビルド後のタグの両方が必要です。別名の一時プロジェクトで外部通信なしのsleepコンテナ2個を起動し、node切り替え、broker維持、復元、設定ドリフトと非対応バージョンの拒否を試します。最後にこの一時プロジェクトを終了します。実際のCatapult起動試験はビルド工程で別に実行します。

## 4. 対象機で適用する

再起動に伴う短い停止があります。まずテスト環境で確認してください。管理者の通常の方法で、設定・鍵・委任データ・チェーン・DBを含む整合性のある復旧用バックアップを確保します。Composeの控えだけではデータ復旧はできません。

ローカルRESTが使える場合は事前に状態を記録します。ポートが異なる場合は `--port 3000` を変更し、アンロック一覧を利用できない構成では `--unlocked` を省きます。RESTを外部に公開する必要はありません。

```bash
cd "$BOOT" && python3 "$KIT/health.py" --unlocked
```

次の操作は設定だけを書き換えます。nodeが公式版で起動中の状態で実行します。適用に失敗したら次のコマンドへ進まず、表示された理由を確認してください。

```bash
cd "$BOOT" && python3 "$KIT/bootstrap.py" apply
```

変更前のファイルを `$BOOT/.stale-peer-c1786bfc.compose.bak` に保存します。機密情報が含まれ得るので共有しないでください。標準の構成で変更するのは次の2項目だけです。

```yaml
services:
    node:
        image: catapult-community/server:gcc-1.0.3.11-stale-peer-c1786bfc
        pull_policy: never
```

これは抜粋です。Compose全体を置き換えないでください。共通の `symbolServerImage`、broker、DB、REST、ボリューム、鍵、`harvesters.dat` は変更しません。必要ならローカルで差分を確認し、次のコマンドでnodeだけを正常停止・再作成します。終了に時間がかかる環境ではタイムアウトを延ばし、強制終了された場合は起動前に状態を確認してください。

```bash
cd "$BOOT" &&
docker compose -f target/docker/docker-compose.yml stop -t 300 node &&
docker compose -f target/docker/docker-compose.yml up -d --no-deps --pull never node &&
python3 "$KIT/bootstrap.py" verify
```

通常運用では従来どおり `symbol-bootstrap run -d` を使えます。スタック全体を止める場合は `symbol-bootstrap stop`、続けて `symbol-bootstrap run -d` です。初回の切り替えは上記のnode限定手順を推奨します。BootstrapによるCompose再生成・アップグレードで編集が消える場合があります。アップグレード前に公式版へ戻し、対象バージョンを再確認してください。ローカル専用タグへのpull、データ初期化、ボリューム削除は不要です。

## 5. 起動後の判定

```bash
cd "$BOOT" && python3 "$KIT/bootstrap.py" verify
python3 "$KIT/health.py" --unlocked
```

- `verify` は設定上のイメージと実際のコンテナのイメージIDを照合します。起動直後はRESTが復帰するまで待ってください。自動ハーベストのある環境では、起動前とアンロックの件数とハッシュを比較します。委任の増減も差になるので、異なる場合は原因を確認し、古いデータをすぐに上書きしないでください。
- 10〜30分を目安に複数回確認し、通常高と確定高の進行を見ます。確定高の更新はネットワークの進行にも依存します。信頼できる同一ネットワークの他ノードと比較してください。通常高との差だけでは同期不良とは判断できません。
- Catapultのログで起動時の `4e27a42 [lab/stale-peer]`、`TASKS`、`FIN WRITERS`、`saving proof for round`、例外の再発を確認します。カウンターの期待値は構成によって異なります。

## 6. 公式版へ戻す

起動できない場合も、Composeが適用直後の内容で公式イメージが残っていれば `rollback` を実行できます。適用後の別の変更があれば上書きを拒否します。その場合はバックアップと比較し、別の変更を残してnodeのイメージとpull設定だけを手動で戻してください。

```bash
cd "$BOOT" &&
python3 "$KIT/bootstrap.py" rollback &&
docker compose -f target/docker/docker-compose.yml stop -t 300 node &&
docker compose -f target/docker/docker-compose.yml up -d --no-deps --pull never node &&
python3 "$KIT/bootstrap.py" verify
```

RESTの復帰後に手順5を繰り返します。切り戻しは実行イメージとCompose設定が対象です。ブロック高、DB、委任情報を過去の状態に巻き戻す操作は行いません。
