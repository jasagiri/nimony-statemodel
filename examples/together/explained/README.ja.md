# まちがった版が止められたとき、クライアントに何が見えるか

> 想定読者: Nim を読めて、動画か題名だけを見た人。live reload のコードは読んでいない (聞いて確かめたのではなく、そう想定した)。省いたもの: 差し替えの内部のしくみ (PR の `doc/live_reload.md` にある)。目安: 3 分。

[English](README.md) · [動画 21](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263) · [ソース](https://github.com/jasagiri/nimony-statemodel/tree/main/examples/together)

**何も見えない。ビルドの間に断られるので、サーバーには一度も入らない。**

## 一枚で

![上から下へ順に並べた手順と、途切れない 2 本の帯 (使っているコードと、データ)](figures/story.ja.svg)

左の帯はサーバーのコードで、数字は「これから呼ぶと、どの段のコードに届くか」。右の帯はサーバーのデータと接続。出力の行は、差し替えない別のプロセス、クライアントのもの。

| 変わるもの | 残るもの | なぜ残せるか |
|---|---|---|
| サーバーの規則。19 と同じ変更 | 接続と、枠が Ann に売れていること | 16 と 19 の組み合わせ。検査は差し替えの前に済み、差し替えは接続に触らない |

## 順に見る

### 1. サーバーが枠を 1 つ売る

サーバーが 1 つの枠を売る。クライアントは 1 本の接続で、Ann と Bob の分を尋ね続ける。

### 2. もう一度売ってしまう版

売れた枠をもう一度売ってしまう版を入れてみる。

<!-- output: diff2 -->
```diff
>     sold: bool
...
<   result = Booking(status: [Away, Away], slotFree: true)
>   result = Booking(status: [Away, Away], slotFree: true, sold: false)
...
<   if b.slotFree and b.status[u] == Away:
<     b.status[u] = Held
<     b.slotFree = false
>   if b.status[u] == Away: b.status[u] = Held
...
<   if b.status[u] == Held: b.status[u] = Paid
>   if b.status[u] == Held and not b.sold:
>     b.status[u] = Paid
>     b.sold = true
```

入らない。クライアントには、これまでどおり答えが返る。

<!-- source: recorded.txt -->
```
 12.75 | 44 Ann Paid, Bob Away
 13.03   the changed source is saved
 13.22 $ bash nimony-statemodel/tools/live.sh reload server.nim
         the build failed, the program runs on unchanged
         server.nim(20, 69) Error: statechart Booking: the running program could break 'SoldOnce': Init, Hold(Ann), Pay(Ann), RELOAD, Hold(Bob), Pay(Bob) leads to status[Ann]=Paid status[Bob]=Paid slotFree=false sold=true
         [left out here: 2 lines with the commands of the build]
         exit code 1
 13.36 | 46 Ann Paid, Bob Away
 13.96 | 48 Ann Paid, Bob Away
```

### 3. 売らない版

今度は、売らない版。

<!-- output: diff3 -->
```diff
<   if b.status[u] == Away: b.status[u] = Held
>   if b.slotFree and b.status[u] == Away: b.status[u] = Held
```

替わった。接続も状態もそのままで、枠が売れたのは 1 回だけ。

<!-- source: recorded.txt -->
```
 28.56 | 96 Ann Paid, Bob Away
 28.59 $ bash nimony-statemodel/tools/live.sh reload server.nim
         applied in 1296.9 ms (build 711.7 ms, link 318.3 ms, program stopped 266.4 ms)
         changed: pay.0.serz854ct1
         changed: `ini.0.serz854ct1
         changed: hold.0.serz854ct1
         changed: initBooking.0.serz854ct1
         NOT in effect yet: ``ini.0.serz854ct1` is still executing its old code; the new version runs when it is called again
         note: global variable `booking.0.serz854ct1` has a new layout and keeps its value; new: `sold.0`
         note: module-level code of `serz854ct1` is not what this program ran when it started, and does not run again
         exit code 0
 29.16 | 98 Ann Paid, Bob Away
 29.77 | 100 Ann Paid, Bob Away
```

## なぜ続けられるか

クライアントは Ann と Bob の分を尋ね続け、問いを数えている。番号は 2 回の差し替えを通して途切れない。接続は 1 本のままで、どの問いにも答えが返っている。ビルドの返事は 19 と同じで、違うのはプログラムがサーバーだということだけ。

## どこまでできるか

- 接続は一度に 1 本、サーバーも 1 つ。いくつもあるときは 17 を見る。
- 大域変数に欄を足す間、サーバーは止まる。ここでは合わせて約 4 分の 1 秒。その間に届いた問いは、長くてもその分だけ待つ。
- nimony-statemodel と nimony-typedwire が要り、PR には入っていない。
- 出力は動画の収録そのもの (macOS arm64)。目で追えるように、公開しているソースより間隔を長くしてある。`$` の行の時刻は、打った時でなく、答えが出た時。時間や回数は、動かすたびに変わる。

05 や 16 のような番号は、ほかの例を指す: [01〜14](https://github.com/jasagiri/nimony/tree/live-examples/examples/live)、[15〜22](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263)。

## 理解度チェック

1. クライアントからは、step 2 も step 3 も同じに見える。どちらが適用されたかは何で分かるか。
<details><summary>答え</summary>差し替えの返事で分かる。終了コードは step 2 が 1、step 3 が 0。</details>

2. 表示の番号が 2 ずつ増えるのはなぜか。
<details><summary>答え</summary>1 周に、Ann と Bob の分で 2 回尋ねるから。</details>

3. 検査が無かったら、まちがいはいつ表に出たか。
<details><summary>答え</summary>Bob の分を尋ねた時点。仮押さえも支払いも通ってしまう。</details>

## 動かしてみる

PR で加わる `nifexec` を含む nimony が要る。動かし方は、この例の [README](https://github.com/jasagiri/nimony-statemodel/blob/main/examples/together/README.md) にある。
