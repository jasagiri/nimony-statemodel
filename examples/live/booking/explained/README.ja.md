# 正しい版でも、動いているプログラムには正しくない、ということはあるか

> 想定読者: Nim を読めて、動画か題名だけを見た人。live reload のコードは読んでいない (聞いて確かめたのではなく、そう想定した)。省いたもの: 差し替えの内部のしくみ (PR の `doc/live_reload.md` にある)。目安: 3 分。

[English](README.md) · [動画 19](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263) · [ソース](https://github.com/jasagiri/nimony-statemodel/tree/main/examples/live/booking)

**ある。新しい規則は、最初から始めれば枠を二重に売らない。だがここではもう売れていて、新しい欄はそれを知らない。**

## 一枚で

![上から下へ順に並べた手順と、途切れない 2 本の帯 (使っているコードと、データ)](figures/story.ja.svg)

左の帯はコードで、数字は「これから呼ぶと、どの段のコードに届くか」。右の帯はデータ。どちらも、上から下まで動き続ける 1 つのプロセスのもの。

| 変わるもの | 残るもの | なぜ残せるか |
|---|---|---|
| `hold` と `pay`、新しい欄 `sold` | 誰が払ったかと、`slotFree` | 新しい版を、自分の始まりからだけでなく、動いているプログラムがいるかもしれない状態のすべてから確かめる |

## 順に見る

### 1. 枠は Ann に売れた

枠は 1 つで、Ann に売れた。mustHold に「売れるのは 1 回まで」と書いてある。

### 2. 先に払った人のものにする

新しい規則: 誰でも仮押さえでき、先に払った人のもの。最初から動かすなら正しい。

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
...
<   echo "one: Ann ", $booking.status[Ann], ", Bob ", $booking.status[Bob]
>   echo "two: Ann ", $booking.status[Ann], ", Bob ", $booking.status[Bob]
```

断られた。枠はもう売れていて、Bob がもう一度買えてしまう。そこまでの手順も示される。

<!-- source: recorded.txt -->
```
 14.09 | one: Ann Paid, Bob Away
 14.32 $ bash nimony-statemodel/tools/live.sh reload booking.nim
         the build failed, the program runs on unchanged
         booking.nim(12, 69) Error: statechart Booking: the running program could break 'SoldOnce': Init, Hold(Ann), Pay(Ann), RELOAD, Hold(Bob), Pay(Bob) leads to status[Ann]=Paid status[Bob]=Paid slotFree=false sold=true
         [left out here: 2 lines with the commands of the build]
         exit code 1
 14.79 | one: Ann Paid, Bob Away
 15.50 | one: Ann Paid, Bob Away
```

### 3. 古い欄も見る

古い欄が知っていることも見るように直す。

<!-- output: diff3 -->
```diff
<   if b.status[u] == Away: b.status[u] = Held
>   if b.slotFree and b.status[u] == Away: b.status[u] = Held
...
<   echo "two: Ann ", $booking.status[Ann], ", Bob ", $booking.status[Bob]
>   echo "three: Ann ", $booking.status[Ann], ", Bob ", $booking.status[Bob]
```

引き継ぎが許され、枠は 1 回しか売れない。

<!-- source: recorded.txt -->
```
 30.47 | three: Ann Paid, Bob Away
 30.55 $ bash nimony-statemodel/tools/live.sh reload booking.nim
         applied in 2047.0 ms (build 1624.0 ms, link 52.3 ms, program stopped 370.6 ms)
         changed: pay.0.boop7kblp1
         changed: initBooking.0.boop7kblp1
         changed: hold.0.boop7kblp1
         changed: step.0.boop7kblp1
         changed: `ini.0.boop7kblp1
         note: global variable `booking.1.boop7kblp1` has a new layout and keeps its value; new: `sold.0`
         note: module-level code of `boop7kblp1` is not what this program ran when it started, and does not run again
         exit code 0
 31.17 | three: Ann Paid, Bob Away
 31.87 | three: Ann Paid, Bob Away
```

## なぜ続けられるか

`soldOnce` には `{.mustHold.}` が付いている。コンパイルの間に、プラグインが `hold` と `pay` で行ける状態をすべて調べる。差し替えのときは、動いている版の状態から始める。Ann は払ったのに、新しい欄 `sold` は `false` で始まる。そこから Bob は仮押さえも支払いもできるので、その手順を示してビルドが止まる。

## どこまでできるか

- プログラムがどう動くべきかについて知っているのは、書いてある規則だけ。
- 状態をすべてたどれる大きさのものしか確かめられない。
- nimony-statemodel が要り、差し替えも付属の `tools/live.sh` を通す。PR には入っていない。
- 出力は動画の収録そのもの (macOS arm64)。目で追えるように、公開しているソースより間隔を長くしてある。`$` の行の時刻は、打った時でなく、答えが出た時。時間や回数は、動かすたびに変わる。

05 や 16 のような番号は、ほかの例を指す: [01〜14](https://github.com/jasagiri/nimony/tree/live-examples/examples/live)、[15〜22](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263)。

## 理解度チェック

1. step 2 を新しいプログラムとして起動するなら、通るか。
<details><summary>答え</summary>通る。最初の 1 件から <code>sold</code> が正しく付くから。</details>

2. `sold` があるのに、step 3 で `slotFree` も見るのはなぜか。
<details><summary>答え</summary><code>sold</code> は差し替えより前の販売を知らない。<code>slotFree</code> は知っている。</details>

3. プラグインが無ければ、`nifexec reload` は step 2 に何と答えたか。
<details><summary>答え</summary>適用し、Bob も買えていた。<code>nifexec</code> が比べるのは型とコードで、その意味ではないから。</details>

## 動かしてみる

PR で加わる `nifexec` を含む nimony が要る。動かし方は、この例の [README](https://github.com/jasagiri/nimony-statemodel/blob/main/examples/live/booking/README.md) にある。
