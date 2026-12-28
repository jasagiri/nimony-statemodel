# コンパイルが通った。自分の状態機械について何が言えるか

> 想定読者: Nim を書けて、自分の状態機械をこのプラグインに渡したい人。モデル検査の道具は使ったことがない (聞いて確かめたのではなく、そう想定した)。[nimony](https://github.com/nim-lang/nimony) は Nim の新しい実装で、プラグインは、それがコンパイル中に動かすこのリポジトリのファイル。省いたもの: 動いているプログラムのコードの差し替え ([動画 19](https://github.com/jasagiri/nimony-statemodel/tree/main/examples/live/booking/explained) にある)。目安: 5 分。

[English](README.md) · [ソース](https://github.com/jasagiri/nimony-statemodel/tree/main/examples/first)

**印を付けた規則は、プログラムが実際に呼ぶ順だけでなく、どんな順で呼んでも成り立つ。ただし、何も確かめていないモジュールもコンパイルは通るので、一度は報告を見る。**

## 一枚で

![オーブンの 4 つの状態と、その間の呼び出し。扉が開いていて加熱中の状態が赤い](figures/states.svg)

オーブンには扉と加熱がある。赤い状態になってはいけない。下の最初の版では、`Start` の次に `OpenDoor` を呼ぶとそこへ着く。

| 見えるもの | 意味 | すること |
|---|---|---|
| `does not always hold: Init, Start, …` | この順で呼ぶと規則が破れる | 遷移を直す。最後の状態が実は問題ないなら、規則が厳しすぎる |
| `statechart` で始まる、ほかのエラー | プラグインが追えない形で状態が変わりうる。規則については何も言っていない | 理由のとおりに直す。多くは、書き込みを遷移の中へ移す |
| 通り、報告に規則の名前がある | 呼び出しで行けるすべての状態で、規則が成り立つ | プログラム全体の検査もする |
| `nobody calls …, and it is not checked` | 規則に見えるが、印が無い | `{.mustHold.}` を付けるか、公開するか、消す |
| 通ったが、報告が無いか、規則の名前が無い | その規則は確かめていない | 型に `{.plugin.}`、規則に `{.mustHold.}` を付ける |

## 順に見る

### 1. 正しく動くプログラムが断られる

型にプラグインのパスを書く。印の `mustHold` は import で入れる。

<!-- source: ../forgets.nim -->
```nim
import "../../src/nim_statemodel/marks"

type
  Door = enum
    Closed, Open
  Oven {.plugin: "../../plugins/nimony/statechart".} = object
    door: Door
    heating: bool
```

続いて、規則と、オーブンを変える 4 つの proc (遷移) がある。`openDoor` は加熱を止め忘れている。

<!-- source: ../forgets.nim -->
```nim
func neverHeatsOpen(o: Oven): bool {.mustHold.} =
  not (o.heating and o.door == Open)

proc start(o: var Oven) =
  if o.door == Closed: o.heating = true

proc stop(o: var Oven) =
  o.heating = false

proc openDoor(o: var Oven) =
  o.door = Open
```

このプログラム自身は、加熱中に扉を開けない。

<!-- source: ../forgets.nim -->
```nim
var oven = initOven()
start oven
stop oven
openDoor oven
echo "door ", $oven.door, ", heating ", $oven.heating
```

それでも断られる。

<!-- source: recorded.txt -->
```
$ nimony c -r forgets.nim
forgets.nim(7, 54) Error: statechart Oven: 'NeverHeatsOpen' does not always hold: Init, Start, OpenDoor leads to door=Open heating=true
exit code 1
```

左から順に、始まり、2 つの呼び出し、着いた状態と読む。プラグインは、プログラムが proc を呼ぶ順を見ない。次に呼ぶ人が別の順で呼ぶかもしれないので、すべての順を試す。起きてはいけない順は、遷移の中に `if` で書く。`start` は扉についてそうしている。

### 2. 1 行で直る

`openDoor` に 2 行目を足す。

<!-- output: fix -->
```diff
>   o.heating = false
```

<!-- source: recorded.txt -->
```
$ nimony c -r oven.nim
door Open, heating false
exit code 0
```

nimony は、プログラムの隣の `statechart/` か、`STATEMODEL_OUT` で指定したディレクトリに報告を書く。`statechart/Oven.report.txt` の最後に、確かめた規則の数と名前が出る。

<!-- source: recorded.txt -->
```
invariants checked while compiling: 1
  NeverHeatsOpen
```

### 3. 断られたが、規則のせいではない

遷移を通さずに、欄へ直接書いた版。

<!-- output: outside -->
```diff
> oven.heating = true
```

<!-- source: recorded.txt -->
```
$ nimony c -r outside.nim
outside.nim(34, 14) Error: statechart Oven: a field of Oven is written outside of a transition
exit code 1
```

このエラーには呼び出しの順が出ていないので、規則が破れたとは言っていない。プラグインが確かめるのは、4 つの proc でできること。ほかの場所での書き込みは確かめられないので、断る。

### 4. 通ったが、何も確かめていない

1 の誤りを残したまま、型にプラグインを付けていない版。

<!-- output: no_plugin -->
```diff
<   Oven {.plugin: "../../plugins/nimony/statechart".} = object
---
>   Oven = object
```

<!-- source: recorded.txt -->
```
$ nimony c -r no_plugin.nim
door Open, heating false
exit code 0
$ cat statechart/Oven.report.txt
(there is no such file)
$ tools/check_program.sh nc no_plugin.nim
no_plugin.nim(14, 1) Error: nobody checks the invariant 'neverHeatsOpen': it takes no machine, which is an object type with {.plugin: "…/statechart".}
exit code 1
```

nimony は通すが、プログラム全体の検査が、誰も読まない規則に気づく。`nc` は、`nimony c --nimcache:nc` が作ったディレクトリ。

### 5. 印を付け忘れた

プラグインは付いているが、規則に印が無い版。

<!-- output: no_mark -->
```diff
< func neverHeatsOpen(o: Oven): bool {.mustHold.} =
---
> func neverHeatsOpen(o: Oven): bool =
```

<!-- source: recorded.txt -->
```
$ nimony c -r no_mark.nim
no_mark.nim(14, 1) Error: statechart Oven: nobody calls 'neverHeatsOpen', and it is not checked; if it must always hold, write {.mustHold.} after its result and put it next to the type Oven, else export or remove it
exit code 1
```

この func はどこからも呼ばれず、確かめる印も無い。つまり何の役にも立っていないので、断る。規則ごとに見るので、4 つのうち 1 つだけ忘れても見つかる。

穴は 1 つ残る。公開した func は、ほかのモジュールが状態を尋ねるためのものかもしれないので、通す。

<!-- output: exported -->
```diff
< func neverHeatsOpen(o: Oven): bool =
---
> func neverHeatsOpen*(o: Oven): bool =
```

<!-- source: recorded.txt -->
```
$ nimony c -r exported.nim
door Open, heating false
exit code 0
$ cat statechart/Oven.report.txt
model: Oven
procs taking var Oven: 4
transitions recognised: 4
IR transitions: 4
Next disjuncts: 4
not recognised as transitions: 0
no invariant is checked: no function has the mark mustHold
not marked mustHold: 1
  neverHeatsOpen
$ tools/check_program.sh nc exported.nim
exit code 0
```

**この場合に分かるのは報告だけ。** ほかのコードから呼んでいる規則も同じ。規則は公開せず、ビルドの台本で名前を確かめる。

```sh
grep NeverHeatsOpen statechart/Oven.report.txt
```

## どこまでできるか

- 知っているのは、書いてある規則だけ。
- 言えるのは、悪い状態にならないこと。良い状態にいつか着くことは言えない。
- 欄に使えるのは `bool`、enum、範囲、その配列。状態は 200 000 個まで。
- ロックの無いスレッドのように、1 つのモジュールからは見えないものは、`tools/check_program.sh` だけが見つける。
- 出力は `examples/first/check.sh` で取った (macOS arm64)。nimony がビルドのコマンドを示す行は省いてある。

## 理解度チェック

1. エラーに出た順の呼び出しを、自分のプログラムは決してしない。無視してよいか。
<details><summary>答え</summary>よくない。規則が成り立つのは、誰もその順で呼ばない間だけ。本当に起こらない順なら、遷移の中の <code>if</code> でそう書く。</details>

2. `a field of Oven is written outside of a transition` と出た。規則は破れているか。
<details><summary>答え</summary>まだ分からない。手順が出ていないので、規則を破る状態が見つかったわけではない。コードを直して初めて、規則を確かめられる。</details>

3. 同僚のモジュールが通り、守るべきことを書いた <code>func</code> もある。何を見るか。
<details><summary>答え</summary>報告。<code>invariants checked while compiling</code> の下に、その規則の名前が要る。その <code>func</code> が公開されているか、どこかから呼ばれていると、<code>mustHold</code> を付け忘れてもエラーにならず、<code>not marked mustHold</code> の下に名前が出る。</details>

## 動かしてみる

```sh
cd examples/first
nimony c -r forgets.nim
```

`NIMONY=<nimony> ./check.sh` は、6 つの版をコンパイルし、出力をこのページと比べる。リポジトリからビルドした nimony で足り、`nifexec` は要らない。プラグインが受け付けるものの一覧は [README](https://github.com/jasagiri/nimony-statemodel#what-is-checked) にある。
