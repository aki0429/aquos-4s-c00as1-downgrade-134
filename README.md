# SHARP AQUOS 4S-C00AS1 ファーム 135 → 134 ダウングレード手順（BS2K・データ放送復旧）

AQUOS 4S-C00AS1 のファームウェアを **135（BS2610010）→ 134（BS1909122）** に戻す手順メモです。

## 症状

- ファーム 135（BS2610010）にすると、`mkra` の BS2K 対応（`--bs2k`）とデータ放送（`mkra-data-helper`）が動かなくなる。
- 134（BS1909122）に戻すと両方復旧する。

## 用意するもの

- SHARP AQUOS 4S-C00AS1 本体
- USB メモリ（MBR + FAT32 1パーティション、ルート直下に `HD30_134.RVP` と `HD30.SIG` の2ファイルだけ）
- 134 の公式ファーム（`HD30_BS1909122.zip` を展開した `HD30_134.RVP` / `HD30.SIG`。このリポジトリの `firmware/` に同梱）
- AQUOS に telnet 接続できる環境（ポート 2323、root）
- （任意）再アップグレード防止用の DNS/HTTP ピンサービス

## 手順

### 1. USB メモリを準備する

MBR + FAT32 1パーティションでフォーマットし、ルート直下に `HD30_134.RVP` と `HD30.SIG` を置く。

> System Volume Information などの余計なファイルは削除。

### 2. USB メモリを挿す

AQUOS 後面の USB ポートに挿す。

### 3. USB 更新メニューを開く

リモコンで

```
ホーム → 設定 → 初期化・更新 → ソフトウェアの更新 → USBメモリー → 開始する
```

### 4. abs のメモリを2か所書き換える

正規の 134 のままだと「134 < 135」と判定され、「すでにインストールされています」で書き込まれない。
そこで `abs` のメモリを2か所書き換える（揮発性、再起動で消える）。

**(a) 現在バージョン文字列を書き換えて「更新あり」と判定させる**

```sh
printf '\xa3\xc2\xa3\xd3\xa3\xb0\xa3\xb0\xa3\xb0\xa3\xb0\xa3\xb0\xa3\xb0\xa3\xb0' > /tmp/ver000.bin
dd if=/tmp/ver000.bin of=/proc/$(pidof abs)/mem bs=1 seek=$((0xE1A968)) conv=notrunc
```

**(b) 更新処理の VERSION_ID 比較分岐を NOP にして、134 でも「VERSION_ID OK」として書き込みへ進ませる**

```sh
printf '\x00\xbf' > /tmp/nop.bin
dd if=/tmp/nop.bin of=/proc/$(pidof abs)/mem bs=1 seek=$((0x502922)) conv=notrunc
```

> (a)(b) は 135 の abs 用アドレス。書き換え後は
> `dd if=/proc/$(pidof abs)/mem bs=1 skip=$((0x502922)) count=2 2>/dev/null | hexdump -C`
> で `00 bf` になっていることを確認。

### 5. USB 更新を実行する

もう一度 USB 更新を実行する。

```
ホーム → 設定 → 初期化・更新 → ソフトウェアの更新 → USBメモリー → 開始する
```

→「完了しました」「一度電源を切りにしてください」と出る。
→ リモコンの電源ボタンで電源を「切」にし、少し待ってから「入」にする。

### 6. 再起動後、134 で起動していれば成功

## 成功確認

- `/usr/bin/abs` の MD5 が `4d5714dbab09648a7e724da54b284bdf`（134 の abs）
- `/etc/verinfo.dat` が `0134`（`ＢＳ１９０９１２２`）
- `mkra` が `--bs2k --channel-type BS4K` 付きで起動
- `mkra-data-helper` が動作し、`/tmp/mt/broadcast-data/` にキャプチャが作成される
- NHK-BS4K などの録画が再開している

## 再アップグレード防止

`www.sharp.co.jp` を LAN 内サーバーに向ける DNS/HTTP ピンサービス（`aquos-fw-pin`）を動かし、
134 の `HD30.XML` / `HD30_134.RVP` / `HD30.SIG` を配信し続ける。
ネットワーク更新チェックでも 134 ＝ 現在になるので 135 には戻らない。

## 注意

- 自己責任で。作業中は電源を切らない。
- USB メモリは必ず必要なファイルだけ（`HD30_134.RVP` と `HD30.SIG` の2つ）。
- AQUOS を再起動すると mirakc の配信がすべて停止するので注意。
- メモリパッチは再起動で消えるが、134 に入った後は不要。

## tools/

このリポジトリには作業で使った補助スクリプトも置いています（環境依存のため参考程度に）。

- `tools/aquos_downgrade.sh` — TV サーバー上で実行するダウングレード補助スクリプト
- `tools/aquos_fw_pin.py` — DNS + HTTP ピンサービス（134 の XML/RVP/SIG を配信）
- `tools/send_netdl_nostdlib.c` — AQUOS へ NetDL メッセージを送るツールのソース
- `tools/aquos_downgrade.cmd` — Windows から SSH 経由で実行するラッパー

※スクリプト内の IP アドレス（`192.168.1.x`）とホスト名（`tvserver`）はサンプルです。ご自身の環境に合わせて書き換えてください。
