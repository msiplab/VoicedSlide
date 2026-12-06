function cfg = defaultConfig()
% DEFAULTCONFIG  VoicedSlide の設定の既定値
%
%   cfg = vs.defaultConfig()
%   共通の項目 (PDF・声・指し棒・字幕の言語・画面など) は SlideCore の slc.defaultConfig。ここは VoicedSlide だけの項目
%   (動画・録音から整理・アフレコ・字幕のファイル・LLM の下書き)。

cfg = slc.defaultConfig();
cfg.pptxFile   = "";            % 入力 pptx (ノートがセリフ。PowerPoint で PDF にする。slc.readPptxNotes / slc.pptxToPdf)
cfg.videoCrf   = 18;            % MP4 の画質 (libx264 の CRF。小さいほど高画質で大きい。18 = ほぼ劣化なし)
cfg.audioBitrate = 192;         % MP4 の音声のビットレート (kbps)
cfg.padBefore  = 0.5;           % 各スライド冒頭の無音 (秒)
cfg.padAfter   = 1.0;           % 各スライド末尾の無音 (秒)
cfg.silentDur  = 3.0;           % セリフが空のスライドの表示時間 (秒)
cfg.voiceSource = "tts";        % 音声の元: "tts" (音声合成) / "recording" (過去の講義の録音を切り貼り。vs.recordingAudio) / "takes" (アフレコ。vs.takeAudio)
cfg.synthBadge   = "all";       % 動画の「合成音声」の印: "all" (合成音声のスライドすべて。既定) / "mixed" (講師の声と混ざるときか似せた声のときだけ) / "off"
cfg.synthBadgeModel = true;     % 印に使ったモデルの名前も載せる (例: 合成音声: GPT-SoVITS v2ProPlus)
cfg.synthBadgeText = "";        % 印の文字 (空なら「合成音声」/ 英語の音声なら "Synthetic voice")
cfg.recDraft     = "auto";      % 録音から整理: セリフのないスライドの説明文 (照合の手がかり): "auto" (LLM) / "llm" / "template" / "none"
cfg.recVideo     = "auto";      % 録音から整理: 同じフォルダの録画 (画面共有) で、話していたときに映っていたスライドを使う: "auto" / "off"
cfg.recVideoOnly = true;        % 録画があるとき、映っていたスライドの手がかりがない文は使わない
cfg.recVideoMinScore = 5;       % 録画の場面とスライドの文字の重なりが、この点数未満なら「分からない」
cfg.recReview    = "auto";      % 録音から整理: 切り貼りした区間を LLM (Ollama) で見直し、選んで並べ直す: "auto" / "off"
cfg.recEmbed     = "auto";      % 録音から整理: 意味の近さ (Ollama の埋め込みモデル) を使う: "auto" / "off"
cfg.embedModel   = "bge-m3";    % 埋め込みモデル (ollama pull bge-m3)
cfg.voiceBright  = 6;           % 講義の録音・吹き込み・講義の声に似せた音声を明るくする量 (dB。0 で使わない。vs.brighten)
cfg.recFallback  = "tts";       % 録音から整理して区間のないスライド: "tts" (セリフを音声合成で読む) / "silent" (無音)
cfg.takeFallback = "tts";       % アフレコで吹き込んでいないスライド: "tts" (音声合成) / "silent" (無音)
cfg.trainText = "auto";         % 学習用の声で読む文: "auto" (セリフ。無ければ組み込みの文) / "script" (セリフ) / "builtin" (組み込みの文。vs.builtinSentences)
cfg.recordings  = "";           % 録音と文字起こしのフォルダ・ファイル (";" で区切って複数。vs.findRecordings)
cfg.segmentFile = "";           % 録音の区間の表 (CSV。vs.writeSegments / vs.readSegments)
cfg.recMaxSec   = 90;           % 録音から整理するときの、1 枚の最大の長さ (秒)
cfg.outputs    = "both";        % 「すべて実行」で作るもの: "both" (MP4 と Premiere 用 XML) / "mp4" (ffmpeg) / "premiere"
cfg.srtMaxChars = 40;           % 字幕 1 枚の最大文字数 (日本語)
cfg.srtMaxCharsEn = 80;         % 字幕 1 枚の最大文字数 (英語)
cfg.htmlOutput = true;          % MP4 と一緒に 1 ファイルの HTML (presentation.html) も作る (vs.writeHtml。1.12.0)
cfg.htmlTitle  = "";            % HTML の題 (空なら PDF の名前)
cfg.htmlJpegQuality = 85;       % HTML に入れるスライドの絵の JPEG の画質 (1〜100)
cfg.htmlMp3Kbps = 64;           % HTML に入れる声の MP3 のビットレート (kbps。ffmpeg が無ければ 16 kHz の WAV)

% BGM と効果音 (vs.soundLayers → slc.mixAudio。MP4 の音声に重ね、Premiere 用 XML では A2・A3)
cfg.sfxTransition = "off";      % スライドの切り替えの効果音: "off" / "chime" / "click" / "pop" (内蔵の音。slc.soundEffect)
cfg.sfxPointer  = "off";        % ポインタが出るときの効果音: "off" / "click" / "pop" / "chime"
cfg.sfxLevel    = -18;          % 効果音の大きさ (ピークの dBFS)
cfg.sfxDir      = "";           % 登録した効果音のフォルダ (「名前.wav」などをセリフの [!名前] で鳴らす。slc.soundNames)
cfg.bgmFile     = "";           % BGM の音声ファイル (WAV・MP3・M4A・AIFF・FLAC。空なら BGM なし。GarageBand などで書き出したもの)
cfg.bgmLevel    = -32;          % BGM の大きさ (鳴っている所の RMS の dBFS。声は約 -20)
cfg.bgmDuck     = 10;           % 話している間と効果音の間に BGM を下げる量 (dB。0 で下げない)
cfg.bgmFade     = 2;            % BGM の始めと終わりのフェード (秒)
cfg.bgmLoop     = true;         % 曲が動画より短ければ繰り返す (つなぎ目はクロスフェード)

% 言語
cfg.subTrack  = true;           % MP4 に字幕トラックを入れるか (SRT は常に出力)

% レーザーポインタ
cfg.pointerOutput = "both";     % "mp4" (動画に描き込む) / "premiere" (XML の V2 に透過 PNG) / "both"

% セリフの自動生成 (全自動)
cfg.llmProvider = "openai";     % "openai" / "ollama" (LLMs with MATLAB アドオンを使用)
cfg.refFile     = "";           % 参考セリフ: 過去の講義のセリフ・書き起こし (.md/.csv/.pdf/.vtt/.srt/.txt) かそのフォルダ
end
