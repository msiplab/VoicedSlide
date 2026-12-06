# VoicedSlide

バージョン 2.0.0（2026-12-06）。変更点は [CHANGELOG.md](CHANGELOG.md) を参照してください。

PDF のスライドとセリフから、ナレーション付きの講義動画を作る MATLAB アプリです。

> **GitHub のリポジトリは公開しています**（[msiplab/VoicedSlide](https://github.com/msiplab/VoicedSlide)・[msiplab/AnimatedSlide](https://github.com/msiplab/AnimatedSlide)・[msiplab/RefactoredSlide](https://github.com/msiplab/RefactoredSlide)・[msiplab/SlideCore](https://github.com/msiplab/SlideCore)）。入れ方は下の「入れ方」にあります。

- Windows の日本語音声で読み上げます。男性（Ichiro）か女性（Haruka・Ayumi）を選べます。
- 音声と字幕の言語を、日本語と英語から別々に選べます。字幕は SRT（Premiere 用）と MP4 の字幕トラックで出力します。
- PowerPoint（.pptx）のノートにセリフを書けます。PowerPoint で PDF に書き出し、ノートに `@click` の行を書けばクリックのアニメーションも段階ごとのページに分けます（`samples/pptx/sample_slides.pptx`）。
- beamer の TeX に `\narration{…}` でセリフを書けます（共通の部品 SlideCore の `latex/s2vnarration.sty`）。セリフは PDF に埋め込まれ、`\pointhere` で数式や図の位置も指せます。
- セリフは、手動で書くほか、テンプレートで下書きを作る（半自動）、LLM で作る（全自動）こともできます。
  - 過去の講義のセリフや書き起こし（Zoom の文字起こし `.vtt` など）を「参考セリフ」にすると、スライドごとに関係する部分を LLM に渡します。
  - ChatGPT などの外部の生成 AI に渡す依頼文を書き出し、返事を取り込むこともできます。
- 読み上げに合わせて、スライド上の語をレーザーポインタで指せます。形（光点・輪・下線・矢印・スポットライト）と色を選べます。
- MP4 動画（ffmpeg）と、Premiere Pro 用の XML・字幕 SRT を出力します。「すべて実行」でどちらを作るかを選べます。
- MP4 と一緒に **1 ファイルの HTML**（`presentation.html`）も作れます。ブラウザで開くと声に合わせてスライドが進み、前後のスライドへの移動・シークバー・字幕の言語の切り替えができます。ポインタと合成音声の印は MP4 と同じで、ネットワークには何も送りません（1.12.0）。
- BGM（手元の曲。話している間は自動で小さく）と効果音（スライドの切り替え・ポインタ）を付けられます。Premiere 用の XML では A2・A3 に置きます。
- PDF の画像化は Photoshop か Poppler（pdftoppm）を選べます。Photoshop が使えないときは pdftoppm に切り替えます。
- 起動時に使えるツールを確認し、使えるものだけを選べるようにします（結果は 1 日キャッシュ）。バージョンと確認結果は「ヘルプ / 使える機能」ボタンで見られます。

## 入れ方（MATLAB を持っている人・持っていない人）

| 使う人 | 入れるもの | 起動 |
|---|---|---|
| **MATLAB を持っている**（A. かんたん） | [Releases](https://github.com/msiplab/VoicedSlide/releases) からツールボックス `VoicedSlide-<版>.mltbx` を取り出してダブルクリック（SlideCore も入る。更新・削除は MATLAB の［アドオン］→［アドオンの管理］） | `VoicedSlideApp` |
| **MATLAB を持っている**（B. 開発する人・最新の main を使う人） | VoicedSlide と SlideCore を、同じ親フォルダに並べて git clone（下のコマンド） | MATLAB で `VoicedSlide` フォルダを開いて `VoicedSlideApp` |
| **MATLAB を持っていない** | 単独アプリは公開していません。MATLAB Compiler を持っている人が `tools/buildApp` で作って渡せます。作り方と、受け取った人の入れ方は [MANUAL.md](MANUAL.md#matlab-を持っていない人) の 3.2 | — |
| **動画を見るだけ** | 何も入れない。できた MP4 を見る | — |
| **配る人が共有フォルダを用意している** | そこにあるツールボックス・フォルダの形・単独アプリのインストーラーのどれか（[MANUAL.md](MANUAL.md) の 3.2） | `VoicedSlideApp`、単独アプリはスタート メニュー |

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

どの形でも、Poppler（`pdftoppm`）・ffmpeg などの外部のツールは、その PC に入れます。単独アプリでは、MATLAB の Whisper（`speechClient`）は使えません（聞き取りは whisper.cpp）。詳しくは [MANUAL.md](MANUAL.md) の「3.2 入れ方」。

## 使い方

```matlab
VoicedSlideApp                 % 起動
VoicedSlideApp("lecture.pdf")  % PDF を開いた状態で起動
VoicedSlideApp("lecture.pptx") % PowerPoint (ノートがセリフ) を PDF にして起動
runtests("tests")              % 単体テスト
```

環境設定と操作方法は [MANUAL.md](MANUAL.md) を参照してください。

> **合成音声の利用上の注意**: 講義動画の一部として公開する（学内 LMS や動画サイトの限定公開）のは一般に想定された使い方です。
> 一般公開や商用利用は、音声合成エンジンの規約を確認してからにしてください。また、
> 音声だけを取り出して配布すること（WAV・音声素材・学習データ）、声をまねる AI の学習に使うこと、
> なりすましに使うことは避けてください。規約は音声合成エンジンごとに違うので、公開前に確認してください。
> 詳しくは [MANUAL.md の 12 章](MANUAL.md#12-合成音声を使うときの注意利用規約) を参照してください。

## 必要なもの

| 区分 | もの | 必要 |
|---|---|---|
| 基本 | Windows 11、MATLAB R2023b 以降（R2026b で動作確認）、Audio / Signal Processing / Image Processing / Text Analytics Toolbox | 必須 |
| 音声合成 | Windows 標準（Haruka）／ Windows 新音声（Ichiro など）／ クラウド ／ 外部コマンド | どれか必須 |
| PDF を画像にする | Adobe Photoshop ／ Poppler（pdftoppm） | どちらか必須 |
| 動画を出力する | Adobe Premiere Pro（XML）／ ffmpeg（MP4） | どちらか必須 |

| PDF の文字を読む | Poppler（pdftotext）、Computer Vision Toolbox（OCR） | 推奨 |
| そのほか | LaTeX（TeX 入力）、LLMs with MATLAB アドオン（OpenAI / Ollama） | 任意 |

MATLAB の Toolbox と Adobe Photoshop / Premiere Pro は、大学や会社の包括ライセンスで使えることがあります（[MANUAL.md の 3 章](MANUAL.md#大学会社のライセンス)）。
macOS・Linux での動作の確認は一部だけですが（macOS は未確認）、外部コマンドの音声合成と Poppler で動かす方法を [MANUAL.md の付録 A](MANUAL.md#付録-a-windows-以外macoslinuxで使う) に書いています。

## 構成

| パス | 内容 |
|---|---|
| `VoicedSlideApp.m` | アプリ本体 |
| `vsSetup.m` | パスの設定（共通の部品 SlideCore を探す。アプリとテストが自動で呼ぶ） |
| `+vs/` | 処理の本体のうち VoicedSlide だけのもの（動画・字幕・Premiere・録音から整理・自分の声で吹き込む・声の学習・pptx・LLM の下書き） |
| `templates/` | ひな形: PDF に添えるセリフ (`template_script.md`) と TeX (beamer) のひな形 (`voicedslide-template.tex`)。英語版は `*_en.md` / `*-en.tex` |
| `samples/` | セリフ・読み替え辞書・ポインタ指定ファイル・TeX・PowerPoint にセリフを書く例・参考セリフ (Zoom の文字起こし) の例 |
| `resources/` | アプリのロゴ（MSIP Lab）、画面の文の英訳（`i18n_en.csv`）、1 ファイルの HTML のひな形（`player.html`）、学習用の声の組み込みの文（`train_sentences_ja.txt`） |
| `tests/` | 単体テスト |
| `docs/tutorial/` | 初心者向けマニュアル（beamer）。セリフは TeX の各フレームに `\narration{…}` で書いてある（読み替え辞書は `voicedslide-tutorial_dict.csv`）。`makeTutorialVideo`（またはこのアプリで `.tex` を開く）で動画にする。英語版は `voicedslide-tutorial-en.tex`（スライドも英語。`makeTutorialVideo(Lang="en")`、声は Kokoro） |
| `docs/manual/` | ユーザーマニュアル（A4、LuaLaTeX）。本文は基本の使い方、複雑な機能は付録。`latexmk voicedslide-manual.tex` で PDF にする（内容は MANUAL.md と同じにそろえる） |
| `tools/publishToMatlabDrive.m` | 利用者に必要なファイルだけを MATLAB Drive にコピーする（配る人が共有フォルダを用意するとき） |
| `tools/buildToolbox.m`・`tools/buildApp.m` | ツールボックス（`.mltbx`。MATLAB を持っている人向け）と、アプリ全体の単独アプリとインストーラー（MATLAB Compiler。MATLAB を持たない人向け）を作る（開発する人・配る人用。単独アプリは公開していません） |
| `tools/sbv2_train.py` | 講師の声で日本語向けの音声（Style-Bert-VITS2）を学習する（AGPL-3.0。下の「ライセンス」） |
| `tools/sovits_train.py` | 講義の声に似せる学習（GPT-SoVITS） |
| SlideCore（別のリポジトリ [msiplab/SlideCore](https://github.com/msiplab/SlideCore)） | AnimatedSlide・RefactoredSlide と共通の部品（`+slc`: 台本・TeX・PDF と指し棒の位置・声の合成・聞き取り・設定、`latex/s2vnarration.sty`、読み上げの `tools/sbv2_tts.py`・`sovits_tts.py`）。git で取り出すときは隣のフォルダ `../SlideCore` に clone する。ツールボックスと、配る人が作るフォルダの形・単独アプリには同梱 |
| `LICENSE` | ライセンス（MIT） |
| `CHANGELOG.md` | 更新履歴 |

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

日本語の音声合成 Open JTalk（pyopenjtalk。SlideCore の `tools/openjtalk_tts.py`）の声 HTS Voice「Mei」と「NIT ATR503 M001」は CC BY 3.0 で、同梱しません（公開する動画には表示が要り、「合成音声」の印に自動で入ります）。

英語の音声合成 Kokoro（Kokoro-82M は Apache-2.0、kokoro-onnx は MIT、espeak-ng は GPL-3.0）は、同梱せずに別のプログラムとして呼び出します（SlideCore の `tools/kokoro_tts.py`）。

ただし、`tools/sbv2_train.py`（と SlideCore の `tools/sbv2_tts.py`）は、AGPL-3.0 の Style-Bert-VITS2 を読み込むので、これらのファイルは GNU Affero General Public License v3.0（AGPL-3.0-or-later）です。Style-Bert-VITS2 そのものは、このリポジトリに入っていません（アプリは、これらのスクリプトを別のプログラムとして呼びます）。
