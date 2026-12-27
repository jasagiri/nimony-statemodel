# データに触る前に、変換が正しいか確かめられるか

> 想定読者: Nim を読めて、動画か題名だけを見た人。live reload のコードは読んでいない (聞いて確かめたのではなく、そう想定した)。省いたもの: 差し替えの内部のしくみ (PR の `doc/live_reload.md` にある)。目安: 3 分。

[English](README.md) · [動画 20](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263) · [ソース](https://github.com/jasagiri/nimony-statemodel/tree/main/examples/together/carry)

**確かめられる。ビルドのときに、今ありうる状態のすべてを変換してみて、その先で何が起こりうるかまで調べる。**

## 一枚で

![上から下へ順に並べた手順と、途切れない 2 本の帯 (使っているコードと、データ)](figures/story.ja.svg)

左の帯はコードで、数字は「これから呼ぶと、どの段のコードに届くか」。右の帯はデータ。どちらも、上から下まで動き続ける 1 つのプロセスのもの。

| 変わるもの | 残るもの | なぜ残せるか |
|---|---|---|
| 型。`Booking` が `Seats` になる | Ann が払ったことと、ほかの人は買えないこと | `upgrade` は、まず 19 のプラグインが読む。実際に走るのは、15 と同じくそのあと |

## 順に見る

### 1. 枠は Ann に売れた

同じ枠が Ann に売れている。表示は Ann、Bob、枠が空いているか。

### 2. `sold` を忘れた変換

新しい型と変換を書く。ただし sold を立て忘れている。

<!-- source: ../v2_forgets.nim -->
```nim
proc upgrade(old: Booking): Seats =
  result = initSeats()
  for u in Users:
    if old.status[u] == Paid: result.place[u] = Paid
```

変換する前に断られた。今の状態から続けると、Bob も買えてしまう。

<!-- source: recorded.txt -->
```
 14.78 | v1: Paid Away false
 14.85 $ bash nimony-statemodel/tools/live.sh reload seats.nim
         the build failed, the program runs on unchanged
         seats.nim(18, 67) Error: statechart Seats: the running program could break 'SoldOnce': Init, Hold(Ann), Pay(Ann), RELOAD (now place[Ann]=Paid place[Bob]=Free sold=false), Take(Bob), Settle(Bob) leads to place[Ann]=Paid place[Bob]=Paid sold=true
         [left out here: 2 lines with the commands of the build]
         exit code 1
 15.48 | v1: Paid Away false
 16.18 | v1: Paid Away false
```

### 3. 売れたことも伝える

売れたことも伝える変換に直す。

<!-- source: ../v2.nim -->
```nim
proc upgrade(old: Booking): Seats =
  result = initSeats()
  for u in Users:
    case old.status[u]
    of Away: result.place[u] = Free
    of Held: result.place[u] = Held
    of Paid: result.place[u] = Paid
    if old.status[u] == Paid: result.sold = true
```

許され、変換された。Ann は支払い済み、Bob は仮押さえだけ、sold は true。

<!-- source: recorded.txt -->
```
 31.66 | v1: Paid Away false
 32.00 $ bash nimony-statemodel/tools/live.sh reload seats.nim
         applied in 1986.8 ms (build 1772.6 ms, link 210.3 ms, program stopped 3.9 ms)
         changed: main.0.seaq6vbu9
         changed: fit.9.Io8maq91
         changed: step.0.seaq6vbu9
         NOT in effect yet: `main.0.seaq6vbu9` is still executing its old code; the new version runs when it is called again
         exit code 0
 32.36 | v2: Paid Held true
 33.07 | v2: Paid Held true
```

## なぜ続けられるか

新しい型には、前の型に無い欄 `sold` がある。最初の `upgrade` はそれを `false` のままにする。プラグインはその先をたどる。Ann は支払い済みなのに `sold` は false なので、Bob も枠を取って払えてしまう。返事には、変換の直後の状態 `now place[Ann]=Paid place[Bob]=Free sold=false` も出る。

## どこまでできるか

- 確かめるのは規則 `soldOnce`。どの規則にも書いていないものを変換で失っても、気づけない。
- nimony-statemodel と nimony-typedwire が要り、PR には入っていない。
- 出力は動画の収録そのもの (macOS arm64)。目で追えるように、公開しているソースより間隔を長くしてある。`$` の行の時刻は、打った時でなく、答えが出た時。時間や回数は、動かすたびに変わる。

05 や 16 のような番号は、ほかの例を指す: [01〜14](https://github.com/jasagiri/nimony/tree/live-examples/examples/live)、[15〜22](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263)。

## 理解度チェック

1. step 3 のあと、枠は売れたのに Bob は `Held`。規則に反するか。
<details><summary>答え</summary>反しない。新しい規則では誰でも仮押さえでき、払えるのは 1 人だけ。</details>

2. `main` は `NOT in effect yet` と出た。困ることはあるか。
<details><summary>答え</summary>ここでは無い。古いループが続くが、そこから呼ぶ <code>step</code> は新しい。</details>

3. 15 では、移し忘れは動かして初めて分かった。ここで先に分かるのはなぜか。
<details><summary>答え</summary>15 は 19 のプラグインを使っていない。状態が名前と金額の seq なので、そのままでは対象にもならない。ここでは変換が無い版もビルドで断られる (<code>v2_silent.nim</code>)。まちがった変換が分かるのは、何がまちがいかを規則が言っているから。</details>

## 動かしてみる

PR で加わる `nifexec` を含む nimony が要る。動かし方は、この例の [README](https://github.com/jasagiri/nimony-statemodel/blob/main/examples/together/carry/README.md) にある。
