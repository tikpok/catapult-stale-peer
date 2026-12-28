# Catapult 1.0.3.11 · stale-peer r1

Community review package · 2026-12-29 · Linux amd64 · GCC Skylake

## 変更記録

2026年12月22日作成のソース差分を12月29日に配布用に整理しました。非公式のパッチです。対象は[公式ソース](https://github.com/symbol/symbol/tree/4e27a429aac13b870e6dac5e29eb53ecab41bd67/client/catapult)のタグ `client/catapult/v1.0.3.11`、コミット `4e27a429aac13b870e6dac5e29eb53ecab41bd67` です。

| 変更対象（client/catapult/src/catapult 以下） | 変更内容 |
|---|---|
| extensions/PeersConnectionTasks.cpp | 接続結果を書き込む直前に現在の登録を確認。古い結果だけを読み飛ばし、残りの処理を続行 |
| ionet/NodeContainer.h | ホストと公開鍵の両方を照合する更新用APIを追加 |
| ionet/NodeContainer.cpp | 登録消失や不一致なら null を返す。既存の厳密なAPIは維持 |

既存の接続補充処理は複数のサービスで共用されています。Votingピア以外にも影響します。公開鍵検証、投票、確定証明検証、ネットワーク識別、ストレージ形式、接続周期と既存の接続の寿命は変更していません。待機中の切断検知の実験的変更は含みません。

The patch skips obsolete asynchronous connection results while holding the node container modifier. Success and failure counters for the remaining entries still update. No general exception handler was added. The change affects shared peer management. It does not close an already opened stale socket. The regression tests use delayed callbacks and documentation-only peer addresses.

## 再現とレビュー

ソースだけを確認する場合は、空の作業場所でキットのディレクトリを `KIT` に指定して実行します。稼働中のソースを直接編集しないでください。

```bash
git clone --depth 1 --branch client/catapult/v1.0.3.11 https://github.com/symbol/symbol.git review &&
cd review &&
test "$(git rev-parse HEAD)" = 4e27a429aac13b870e6dac5e29eb53ecab41bd67 &&
git apply --check "$KIT/patches/stale-peer.patch" &&
git apply "$KIT/patches/stale-peer.patch" &&
git diff --check &&
git diff --stat
```

| Input | Identifier |
|---|---|
| Patch SHA-256 | `c1786bfc4cd09141b2a6d1a8770d46579bae4ed0b6fa079d5bbabb5f02203e1b` |
| Official server image ID | `sha256:bd950a1fa7f22b3a09772bbd75d754935635e6c8ed96b40b5b6b9433ee887dc3` |
| Server image digest | `sha256:081f5a7525e5005a520b106400ea016221519f48bfd853449c2c315613d5d1ba` |
| GCC build image digest | `sha256:8890c934ddad8623465ebe39718ae192f90627a6462236edeae5fbbef30d6f92` |
| OpenSSL 4.0.3 archive SHA-256 | `325b5c806167c13b40b1ffeadfe0248197c00eccc4cf123ec1e28d2d2fd216d9` |

The build generates OpenSSL 4.0.3 headers and links against the matching libraries from the official server. It keeps the existing upstream dependencies. The local Git branch name `lab/stale-peer` reproduces the reference version marker. Only the patch, test code, scripts, documentation, notices and checksums are distributed.

## 検証範囲

元の検証では、ホスト変更後に旧候補から成功またはタイムアウトの通知が届く順序をテストしました。旧候補の通知だけを除外し、他の候補の成績と次の接続処理を確認します。ビルド手順にもこの2件を含めています。

- `tests/ReleasePeerTests.cpp` はテストターゲットだけに追加されます。実際の外部ピアは使いません。
- ビルド時に extensions、ionet、finalization と追加2件の100巡を実行します。起動試験は外部通信を遮断したコンテナでテストネット初期データと一時証明書を使用します。実行後にテスト用の鍵は残りません。
- `reference-runtime.sha256` は参照ビルドのファイル照合用です。ビルド日時などに依存するDockerイメージIDの一致は求めません。ラベルとファイルの照合は配布者の電子署名ではありません。
- Compose試験は設定変更とコンテナの入れ替えを確認します。実ネットワークでの同期、委任アカウントの引き継ぎ、特定の環境での復元や無停止運用は保証しません。Composeの再生成や独自の運用ツールとの併用は事前に検証してください。

## r1 検証結果 ｜ Validation record

2026年12月29日。取得済みの公式リポジトリと依存物を使い、新しい作業ディレクトリでソースから再ビルドしました。Dockerのレイヤー作成ではローカルキャッシュが使われました。外部ネットワークからの新規ダウンロードはこの試験に含みません。

| Check | Result |
|---|---|
| Clean patch application and diff | 3 files, 22 additions, 3 deletions |
| GCC tests | 321 extensions, 566 ionet, 533 finalization passed |
| Delayed completion regression tests | 2 cases × 100 rounds passed |
| Runtime comparison | All 47 files matched the reference SHA-256 values |
| Dynamic linking and offline testnet startup | Passed, 2 graceful stops |
| File checks | All 6 passed, reproducible with `python3 -B tests/test_bootstrap.py` |
| Compose v2.35.1, isolated sleep containers | Official → patched → official, same broker ID. Rejected double application, unrelated edits on rollback and unsupported image. |

The build used cached upstream inputs. Fetching them from the public network was not tested. No production deployment is part of this test.

## License and notices

The affected upstream files carry these notices.

- Copyright (c) 2016-2019, Jaguar0625, gimre, BloodyRookie, Tech Bureau, Corp.
- Copyright (c) 2020-present, Jaguar0625, gimre, BloodyRookie.

The patch and accompanying kit code are provided under LGPL-3.0-or-later, without warranty. Upstream notices and license texts are included in [licenses](licenses/). External dependencies and container images retain their respective licenses. This is an independent community modification with no upstream endorsement.
