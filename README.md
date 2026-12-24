# VoicedSlide

バージョン 2.0.0（2026-12-06）。変更点は [CHANGELOG.md](CHANGELOG.md) を参照してください。

PDF のスライドとセリフから、ナレーション付きの講義動画を作る MATLAB アプリです。

姉妹のアプリは [AnimatedSlide](https://github.com/msiplab/AnimatedSlide)・[RefactoredSlide](https://github.com/msiplab/RefactoredSlide)・[CraftedSlide](https://github.com/msiplab/CraftedSlide)（スライドと台本から Minecraft のワールドを作る。公開の準備中）、共通の部品は [SlideCore](https://github.com/msiplab/SlideCore) です。使い方の説明は [MANUAL.md](MANUAL.md) にあります。

## できること

| 分野 | できること | マニュアル |
|---|---|---|
| 読み上げ | Windows の日本語音声 (男性 Ichiro、女性 Haruka・Ayumi)。ほかの音声合成も選べる | [3.5 節](MANUAL.md#35-日本語音声を確認するどちらか必須) |
| 言語 | 音声と字幕の言語を、日本語と英語から別々に選ぶ | [6 章](MANUAL.md#日本語と英語音声と字幕の言語) |
| セリフを書く場所 | 台本 (.md)、PowerPoint のノート、beamer の TeX (`\narration{…}`) | [6 章](MANUAL.md#6-セリフを用意する手動半自動全自動) |
| セリフの作り方 | 手で書く、テンプレートで下書き、LLM で作る、外部の生成 AI に頼む | [6 章](MANUAL.md#6-セリフを用意する手動半自動全自動) |
| レーザーポインタ | 読み上げに合わせて、スライドの語を指す。形と色を選べる | [7 章](MANUAL.md#7-レーザーポインタ手動半自動全自動) |
| 出力 | MP4 (ffmpeg)、Premiere Pro 用の XML、字幕 (SRT と MP4 の字幕トラック) | [8 章](MANUAL.md#8-出力ファイルと-premiere-pro-での仕上げ) |
| 1 ファイルの HTML | ブラウザで、声に合わせてスライドが進む。ネットワークには何も送らない | [8 章](MANUAL.md#html-で配る1-ファイルの-html) |
| BGM と効果音 | 手元の曲を BGM に (話している間は自動で小さく)。切り替えとポインタに効果音 | [8 章](MANUAL.md#bgm-と効果音を付ける) |
| 署名 | 書き出した MP4・字幕・HTML に署名のファイル (.slcsig) を付ける | [8 章](MANUAL.md#署名を付けるなりすましへの備え) |

補足は次のとおりです。

- PowerPoint は、ノートに `@click` の行を書くと、クリックのアニメーションも段階ごとのページに分けます (見本は `samples/pptx/sample_slides.pptx`)。
- TeX は、セリフが PDF に埋め込まれます。`\pointhere` で数式や図の位置も指せます。
- 過去の講義のセリフや書き起こし (Zoom の `.vtt` など) を「参考セリフ」にすると、スライドごとに関係する部分を LLM に渡します。
- PDF の画像化は、Photoshop か Poppler (`pdftoppm`) を選べます。
- 起動のときに使えるツールを確かめ、使えるものだけを選べるようにします。結果は［ヘルプ / 使える機能］で見られます。

## 入れ方（MATLAB を持っている人・持っていない人）

| 使う人 | 入れるもの | 起動 |
|---|---|---|
| **MATLAB を持っている**（A. かんたん） | [Releases](https://github.com/msiplab/VoicedSlide/releases) のツールボックス `VoicedSlide-<版>.mltbx` をダブルクリック（SlideCore も入る） | `VoicedSlideApp` |
| **MATLAB を持っている**（B. 開発する人・最新の main を使う人） | VoicedSlide と SlideCore を、同じ親フォルダに並べて git clone（下のコマンド） | `VoicedSlide` のフォルダで `VoicedSlideApp` |
| **MATLAB を持っていない** | 単独アプリは公開していません。MATLAB Compiler を持つ人が `tools/buildApp` で作って渡せます（[MANUAL.md の 3.2](MANUAL.md#matlab-を持っていない人)） | — |
| **動画を見るだけ** | 何も入れない。できた MP4 を見る | — |
| **配る人が共有フォルダを用意している** | そこにあるツールボックス・フォルダの形・単独アプリのどれか（[MANUAL.md の 3.2](MANUAL.md#32-入れ方matlab-を持っている人持っていない人)） | `VoicedSlideApp`、単独アプリはスタート メニュー |

ツールボックスの更新と削除は、MATLAB の［アドオン］→［アドオンの管理］で行います。

B のコマンド:

```bash
git clone https://github.com/msiplab/SlideCore.git
git clone https://github.com/msiplab/VoicedSlide.git
```

```matlab
cd VoicedSlide      % 取り出した VoicedSlide のフォルダ
VoicedSlideApp      % 起動 (隣の SlideCore を自動で見つける)
```

git を使わないときは、GitHub の［Code］→［Download ZIP］で 2 つとも取り出し、フォルダの名前を `VoicedSlide`・`SlideCore` に直して並べます。SlideCore は 0.19.0 以上が要ります。

どの形でも、次の点は同じです。詳しくは [MANUAL.md の 3.2](MANUAL.md#32-入れ方matlab-を持っている人持っていない人) にあります。

- Poppler（`pdftoppm`）・ffmpeg などの外部のツールは、その PC に入れます。
- 単独アプリでは、MATLAB の Whisper（`speechClient`）は使えません（聞き取りは whisper.cpp）。

## 使い方

```matlab
VoicedSlideApp                 % 起動
VoicedSlideApp("lecture.pdf")  % PDF を開いた状態で起動
VoicedSlideApp("lecture.pptx") % PowerPoint (ノートがセリフ) を PDF にして起動
runtests("tests")              % 単体テスト
```

環境設定と操作方法は [MANUAL.md](MANUAL.md) を参照してください。

### 合成音声の利用上の注意

- 講義動画の一部として公開する（学内 LMS や動画サイトの限定公開）のは、一般に想定された使い方です。
- 一般公開や商用利用は、音声合成エンジンの規約を確認してからにしてください。規約はエンジンごとに違います。
- 音声だけを取り出して配布すること（WAV・音声素材・学習データ）、声をまねる AI の学習に使うこと、なりすましに使うことは避けてください。

詳しくは [MANUAL.md の 12 章](MANUAL.md#12-合成音声を使うときの注意利用規約) にあります。

## 必要なもの

| 区分 | もの | 必要 |
|---|---|---|
| 基本 | Windows 11、MATLAB R2023b 以降（R2026b で動作確認）、Audio / Signal Processing / Image Processing / Text Analytics Toolbox | 必須 |
| 音声合成 | Windows 標準（Haruka）／ Windows 新音声（Ichiro など）／ クラウド ／ 外部コマンド | どれか必須 |
| PDF を画像にする | Adobe Photoshop ／ Poppler（pdftoppm） | どちらか必須 |
| 動画を出力する | Adobe Premiere Pro（XML）／ ffmpeg（MP4） | どちらか必須 |
| PDF の文字を読む | Poppler（pdftotext）、Computer Vision Toolbox（OCR） | 推奨 |
| そのほか | LaTeX（TeX 入力）、LLMs with MATLAB アドオン（OpenAI / Ollama） | 任意 |

補足は次のとおりです。全部の一覧は [MANUAL.md の 2 章](MANUAL.md#2-必要なもの) にあります。

- MATLAB の Toolbox と Adobe Photoshop / Premiere Pro は、大学や会社の包括ライセンスで使えることがあります（[MANUAL.md の 3 章](MANUAL.md#大学会社のライセンス)）。
- macOS・Linux での動作の確認は一部だけです（macOS は未確認）。外部コマンドの音声合成と Poppler で動かす方法は、[MANUAL.md の付録 A](MANUAL.md#付録-a-windows-以外macoslinuxで使う) にあります。

## 構成

| パス | 内容 |
|---|---|
| `VoicedSlideApp.m` | アプリ本体 |
| `vsSetup.m` | パスの設定（SlideCore を探す。アプリとテストが自動で呼ぶ） |
| `+vs/` | VoicedSlide だけの処理（動画・字幕・Premiere・録音の整理・吹き込み・声の学習・pptx・LLM の下書き） |
| `templates/` | セリフと TeX (beamer) のひな形（日本語・英語） |
| `samples/` | セリフ・読み替え辞書・ポインタの指定・TeX・PowerPoint・参考セリフの例 |
| `resources/` | ロゴ、画面の文の英訳、1 ファイルの HTML のひな形、学習用の声の文 |
| `tests/` | 単体テスト |
| `docs/tutorial/` | チュートリアル（beamer。セリフは各フレームの `\narration{…}`）。`makeTutorialVideo` で動画にする。英語版は `makeTutorialVideo(Lang="en")` |
| `docs/manual/` | ユーザーマニュアルの TeX（A4、LuaLaTeX）。内容は MANUAL.md と同じ |
| `tools/buildToolbox.m` | ツールボックス（`.mltbx`）を作る |
| `tools/buildApp.m` | 単独アプリとインストーラーを作る（MATLAB Compiler。単独アプリは公開していません） |
| `tools/publishToMatlabDrive.m` | 利用者に要るファイルだけを MATLAB Drive に写す（配る人用） |
| `tools/sbv2_train.py` | 講師の声で日本語向けの音声（Style-Bert-VITS2）を学習する（AGPL-3.0） |
| `tools/sovits_train.py` | 講義の声に似せる学習（GPT-SoVITS） |
| `LICENSE`・`CHANGELOG.md` | ライセンス（MIT）・更新履歴 |

共通の部品 [SlideCore](https://github.com/msiplab/SlideCore)（`+slc`、`latex/s2vnarration.sty`、読み上げの `tools/*_tts.py`）は別のリポジトリです。git で取り出すときは、隣のフォルダ `../SlideCore` に clone します。ツールボックスと、配る人が作るフォルダの形・単独アプリには同梱しています。

## 開発について

開発には MATLAB Agentic Toolkit と Claude Code を利用しました。

## 公式の配布元

- 公式の配布元は、このリポジトリ（<https://github.com/msiplab/VoicedSlide>）と、その [Releases](https://github.com/msiplab/VoicedSlide/releases) だけです。ほかの場所で配られているものの中身は、作者は保証しません。
- Releases のツールボックス（`.mltbx`）には、SHA-256 の値をリリースの説明に載せています。受け取ったファイルは、次のコマンドの結果と比べて確かめられます。
  - Windows: `certutil -hashfile VoicedSlide-<版>.mltbx SHA256`
  - Linux: `sha256sum VoicedSlide-<版>.mltbx`　macOS: `shasum -a 256 VoicedSlide-<版>.mltbx`
- リリースのタグには、作者の署名を付けています（`git tag -v v<版>`）。
- ライセンスが許すのは、ソフトウェアの利用・改変・再配布です。作者や研究室（MSIP Lab, Niigata University）の名前を、改変したものの宣伝や保証に使う許可は含みません。改変して配るときは、改変したものであることが分かるようにしてください。
- 作者や研究室を名乗る偽の配布物や、書き換えられた配布物を見つけたら、[Issues](https://github.com/msiplab/VoicedSlide/issues) で知らせてください。

## ライセンス

MIT License（[LICENSE](LICENSE)）。Copyright (c) 2026 Shogo Muramatsu

外の音声合成は、どれも同梱せず、別のプログラムとして呼びます。

| もの | ライセンス | 注意 |
|---|---|---|
| Open JTalk の声 HTS Voice「Mei」「NIT ATR503 M001」 | CC BY 3.0 | 公開する動画には表示が要ります（「合成音声」の印に自動で入ります） |
| Kokoro（英語の音声合成） | Kokoro-82M は Apache-2.0、kokoro-onnx は MIT、espeak-ng は GPL-3.0 | SlideCore の `tools/kokoro_tts.py` が呼びます |
| Style-Bert-VITS2 | AGPL-3.0 | 読み込んで使う `tools/sbv2_train.py` と、SlideCore の `tools/sbv2_tts.py` は AGPL-3.0-or-later です |
