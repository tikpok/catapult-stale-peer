## Symbolノード運営者向け ｜ Catapult 1.0.3.11 非公式パッチ r1

ピアの接続待ち中に登録が変わると、古い結果を記録する際に `cannot provision connection state for unknown node` が発生し、接続補充が途切れる場合があります。この例外の後に `TASKS` が減り、`FIN WRITERS` が0のままで確定高が進まない場合に検討できる修正です。

接続先のホストと公開鍵を再確認し、古い結果だけをスキップします。投票と確定証明の判定には変更がありません。通常のピア入れ替えや共有IPからの監視通信による切断は対象外です。

対象はLinux amd64（Skylake互換）の `symbolplatform/symbol-server:gcc-1.0.3.11` です。ソース差分、ビルドと回帰テスト、標準のSymbol Bootstrap構成向けの適用・切り戻し手順を同梱しています。公式リリースではありません。差分をレビューし、バックアップと検証環境を用意してからご利用ください。不具合を報告する際は鍵、設定ファイル、未加工のログを投稿しないでください。

## Symbol node operators · Unofficial Catapult 1.0.3.11 patch r1

This patch addresses one cause of interrupted peer replenishment. It ignores obsolete connection results when a peer disappears or changes during an asynchronous batch. Check for `cannot provision connection state for unknown node` followed by a drop in tasks, persistent zero finalization writers and stalled proof saves. The change does not alter voting or proof validation, or address shared-IP monitoring traffic.

For the pinned GCC 1.0.3.11 image on Skylake-compatible Linux amd64 only. This source kit includes the diff, build and regression tests, standard Symbol Bootstrap steps and rollback instructions. Review the patch, back up your node and test away from production first. Please keep keys, configuration and raw logs private.
