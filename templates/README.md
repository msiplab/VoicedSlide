# ひな形（VoicedSlide） / Templates

自分の講義動画を作るときの出発点です。どちらか一方を写して使います。日本語版と英語版（`_en` / `-en`）があります。

| ファイル | 使いかた |
|---|---|
| `template_script.md`（英語版 `template_script_en.md`） | **PDF に添えるセリフ**。スライドの PDF（PowerPoint・Keynote・Google スライドなど何で作ってもよい）と同じフォルダに `<PDF の名前>_script.md` という名前で写し、セリフを書きます。アプリで PDF を選ぶと読み込みます。TeX は要りません |
| `voicedslide-template.tex`（英語版 `voicedslide-template-en.tex`） | **TeX（beamer）で書く**ときのひな形。スライドとセリフ（`\narration`）を 1 つのファイルに書きます。アプリの［PDF…］からこの tex を開くと組版して読み込みます（写した先でもそのまま組版できます） |
| `latexmkrc` | このフォルダのままコマンドで組版するときの設定（`latexmk voicedslide-template.tex`）。アプリで開くときは要りません |

英語版を使うときは、アプリの設定で［音声の言語］と［字幕の言語］を English にします。

PowerPoint で作るときは、ノートにセリフを書いて pptx をそのまま開くこともできます（マニュアルの「PowerPoint（.pptx）のノートにセリフを書く」）。書き方の詳しい説明は [MANUAL.md](../MANUAL.md)。見本は `samples/`（`script/sample_script.md`・`tex/sample_narration.tex`・`pptx/sample_slides.pptx`）と、チュートリアル `docs/tutorial/voicedslide-tutorial.tex`。

## English

Starting points for your own narrated lecture video. Copy one of them.

| File | Use |
|---|---|
| `template_script_en.md` | **Narration for a PDF.** Copy it next to your slide PDF (made with PowerPoint, Keynote, Google Slides, …) as `<PDF name>_script.md` and write the narration. The app reads it when you choose the PDF. No TeX needed |
| `voicedslide-template-en.tex` | **Beamer (TeX)**: slides and narration (`\narration[en]`) in one file. Open it with [PDF…] in the app; the app typesets and reads it |
| `latexmkrc` | Settings for typesetting in this folder from the command line (`latexmk voicedslide-template-en.tex`) |

In the app's settings set **Audio language = English** and **Subtitle language = English**.
