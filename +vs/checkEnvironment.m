function env = checkEnvironment(cfg)
% CHECKENVIRONMENT  使える機能 (Toolbox・外部ツール・音声・LLM など) を調べる
%
%   env = vs.checkEnvironment(cfg)
%
%   env.items : table (group, name, need, ok, detail)。ヘルプ画面にそのまま表示する
%               need: "必須" / "どちらか必須" / "推奨" / "任意"
%   env.ttsCommand : 見つけたコマンド (slc.findTtsCommand)。なければ ""。設定が空か {in}・{out} がないときに使う
%   env.has   : 構造体。設定の選択肢を絞るのに使う
%     toolboxes, vision, systemSpeech, winrt, cloud, command, asr, photoshop, poppler, pdftotext, pdfdetach,
%     ffmpeg, premiere, latex, powerpoint, llmAddon, openai, ollama
%   調べるのに数秒かかる (WinRT の音声の一覧・Ollama への接続など)。

items = table(strings(0, 1), strings(0, 1), strings(0, 1), false(0, 1), strings(0, 1), ...
    VariableNames=["group", "name", "need", "ok", "detail"]);
has = struct();

% --- MATLAB と Toolbox ---
items = add(items, "MATLAB", "MATLAB", vs.tr("必須"), true, version);
tb = ["audio", "Audio Toolbox", "Audio_System_Toolbox"; "signal", "Signal Processing Toolbox", "Signal_Toolbox"; ...
      "images", "Image Processing Toolbox", "Image_Toolbox"; "textanalytics", "Text Analytics Toolbox", "Text_Analytics_Toolbox"];
ok = true(1, size(tb, 1));
for i = 1:size(tb, 1)
    ok(i) = toolboxOk(tb(i, 1), tb(i, 3));
    items = add(items, "MATLAB", tb(i, 2), vs.tr("必須"), ok(i), ternary(ok(i), vs.tr("使えます"), vs.tr("インストールされていないか、ライセンスがありません")));
end
has.toolboxes = all(ok);
has.vision = toolboxOk("vision", "Video_and_Image_Blockset");
items = add(items, "MATLAB", "Computer Vision Toolbox", vs.tr("推奨"), has.vision, ...
    ternary(has.vision, vs.tr("文字認識 (OCR) で位置を探せます"), vs.tr("OCR は使えません (PDF の文字情報だけで探します)")));

% --- 音声の元 (音声合成のどれか、またはマイクで吹き込む。どれか 1 つあればよい。講義の録音を使うときはどれも要らない) ---
v = slc.listVoices("windows");
has.systemSpeech = any(startsWith(v.language, "ja"));
items = add(items, vs.tr("音声の元"), vs.tr("Windows 標準 (System.Speech)"), vs.tr("どちらか必須"), has.systemSpeech, voiceText(v));
v = slc.listVoices("winrt");
has.winrt = any(startsWith(v.language, "ja"));
items = add(items, vs.tr("音声の元"), vs.tr("Windows 新音声 (WinRT。男性 Ichiro など)"), vs.tr("どちらか必須"), has.winrt, voiceText(v));
has.cloud = false;
try %#ok<TRYNC>
    speechClient("Microsoft");
    has.cloud = true;
end
items = add(items, vs.tr("音声の元"), vs.tr("クラウド (speechClient)"), vs.tr("どちらか必須"), has.cloud, ...
    ternary(has.cloud, vs.tr("使えます"), vs.tr("speechClient のアドオンと認証情報が設定されていません")));
% 入っているツール (say・Open JTalk など) は、設定の有無にかかわらず探す (結果は 1 日とっておくので、
% 設定があったときに探さずにおくと、後で設定が空になっても入れられなかった)
[found, tool] = slc.findTtsCommand(cfg.audioLang);
valid = isfield(cfg, "ttsCommand") && contains(cfg.ttsCommand, "{in}") && contains(cfg.ttsCommand, "{out}");
has.command = valid || found ~= "";
if valid
    d = cfg.ttsCommand;
elseif found ~= ""
    d = tool + vs.tr(" が見つかりました (設定の「外部コマンド」が空か {in}・{out} がないときに入れます): ") + found;
else
    d = vs.tr("設定されていません (Windows 以外で使うとき。MANUAL.md 付録 A)");
end
items = add(items, vs.tr("音声の元"), vs.tr("外部コマンド (macOS の say・Open JTalk など)"), vs.tr("どちらか必須"), has.command, d);

% --- 講義の声に似せる音声合成 (GPT-SoVITS。PC の中) ---
[sroot, ~] = slc.findSovits(cfg);
has.sovits = sroot ~= "";
d = vs.tr("見つかりません (使うときは GPT-SoVITS を入れる。MANUAL.md 6 章)");
if has.sovits, d = vs.tr("見つかりました: ") + sroot; end
items = add(items, vs.tr("音声の元"), vs.tr("講義の声に似せる (GPT-SoVITS)"), vs.tr("どちらか必須"), has.sovits, d);

% --- 日本語向けの音声合成 (Style-Bert-VITS2 JP-Extra。PC の中。講師の声で学習して使う) ---
[broot, ~] = slc.findSbv2(cfg);
has.sbv2 = broot ~= "";
d = vs.tr("見つかりません (使うときは Style-Bert-VITS2 を入れる。MANUAL.md 6 章)");
if has.sbv2, d = vs.tr("見つかりました: ") + broot; end
items = add(items, vs.tr("音声の元"), vs.tr("日本語向けの音声合成 (Style-Bert-VITS2)"), vs.tr("どちらか必須"), has.sbv2, d);

% --- 日本語の音声合成 (Open JTalk / pyopenjtalk。PC の中。男性 M001・女性 Mei) ---
[ojtPy, ~, ~, ojtWhy] = slc.findPyOpenJTalk(cfg);
has.pyopenjtalk = ojtPy ~= "";
d = ojtWhy; if has.pyopenjtalk, d = vs.tr("見つかりました: ") + ojtPy; end
items = add(items, vs.tr("音声の元"), vs.tr("日本語の音声合成 (Open JTalk / pyopenjtalk)"), vs.tr("どちらか必須"), has.pyopenjtalk, d);

% --- 英語の音声合成 (Kokoro。PC の中。英語のセリフ用) ---
kroot = slc.findKokoro(cfg);
has.kokoro = kroot ~= "";
d = vs.tr("見つかりません (英語の声を使うときは Kokoro を入れる。MANUAL.md 付録)");
if has.kokoro, d = vs.tr("見つかりました: ") + kroot; end
items = add(items, vs.tr("音声の元"), vs.tr("英語の音声合成 (Kokoro)"), vs.tr("どちらか必須"), has.kokoro, d);

% --- マイク (自分の声で吹き込む。音声合成の代わりになる) ---
has.mic = false; d = vs.tr("入力の機器が見つかりません");
try
    [has.mic, why] = slc.hasSoundInput();
    if has.mic
        di = audiodevinfo;
        d = vs.tr("入力の機器: ") + join(string({di.input.Name}), "、") + vs.tr(" (本当に録れるかは［マイクのテスト］で確かめます)");
    elseif why ~= ""
        d = why;
    end
catch
end
items = add(items, vs.tr("音声の元"), vs.tr("マイク (自分の声で吹き込む)"), vs.tr("どちらか必須"), has.mic, d);

% --- 文字起こし (過去の講義の録音から整理するときだけ。PC の中で行う) ---
asrFound = strings(0, 1);
[mw, ~, mwWhy] = slc.hasMatlabWhisper(cfg);
if mw, asrFound(end+1) = vs.tr("MATLAB の Whisper (Audio Toolbox)"); end
if ~isfield(cfg, "whisperCpp"), cfg.whisperCpp = "whisper-cli"; cfg.whisperModel = ""; end
[wexe, wmodel, wvad] = slc.findWhisper(cfg);
if wexe ~= "" && wmodel ~= ""
    v = vs.tr("VAD のモデル: ") + wvad;
    if wvad == "", v = vs.tr("VAD のモデルがありません: models/download-vad-model で silero-v6.2.0 を入れる"); end
    asrFound(end+1) = "whisper.cpp (" + wmodel + "。" + v + ")";
end
has.asr = ~isempty(asrFound);
d = vs.tr("見つかりません (MATLAB の Whisper は、アドオン エクスプローラーで「Audio Toolbox Interface for SpeechBrain and Torchaudio Libraries」を入れると使えます。MANUAL.md 6 章)");
if has.asr, d = join(asrFound, ", "); end
if ~mw && mwWhy ~= "", d = d + vs.tr("。MATLAB の Whisper: ") + mwWhy; end
items = add(items, vs.tr("文字起こし"), vs.tr("Whisper (whisper.cpp など。PC の中で行う)"), vs.tr("任意"), has.asr, d);

% --- PDF を画像にする (どちらか必須) ---
try
    winqueryreg("HKEY_CLASSES_ROOT", "Photoshop.Application\CLSID", "");
    has.photoshop = true;
catch
    has.photoshop = false;
end
items = add(items, vs.tr("PDF を画像にする"), "Adobe Photoshop", vs.tr("どちらか必須"), has.photoshop, ...
    ternary(has.photoshop, vs.tr("インストールされています (COM で操作)"), vs.tr("見つかりません")));
[has.poppler, d] = toolOk(cfg.pdftoppm, "-v");
items = add(items, vs.tr("PDF を画像にする"), "Poppler (pdftoppm)", vs.tr("どちらか必須"), has.poppler, d);
ptt = slc.popplerTool(cfg, "pdftotext");
[has.pdftotext, d] = toolOk(ptt, "-v");
if has.pdftotext                                 % Xpdf 版 (Git 付属など) は語の位置を出せない
    [~, h] = system(sprintf('"%s" -h', ptt));
    if ~contains(h, "-bbox-layout")
        has.pdftotext = false;
        d = d + vs.tr(" は Xpdf 版で語の位置を出せません。Poppler を入れてください");
    end
end
items = add(items, vs.tr("PDF の文字を読む"), "Poppler (pdftotext)", vs.tr("推奨"), has.pdftotext, ...
    ternary(has.pdftotext, d, ternary(strlength(d) > 0 && contains(d, "Xpdf"), d, ...
    vs.tr("ポインタの位置探し・セリフの下書きが OCR だけになります"))));
[has.pdfdetach, d] = toolOk(slc.popplerTool(cfg, "pdfdetach"), "-v");
items = add(items, vs.tr("PDF の文字を読む"), "Poppler (pdfdetach)", vs.tr("推奨"), has.pdfdetach, ...
    ternary(has.pdfdetach, d, vs.tr("tex で書いたセリフ (PDF の添付) を読めません")));

% --- 動画を出力する (どちらか必須) ---
if ismac
    pp = dir("/Applications/Adobe Premiere Pro*");
else
    pp = dir(fullfile(getenv("ProgramFiles"), "Adobe", "Adobe Premiere Pro*"));
end
has.premiere = ~isempty(pp);
d = vs.tr("見つかりません (XML は作れますが、仕上げに Premiere Pro が必要)");
if has.premiere, d = string(pp(end).name); end   % ternary は両方を評価するので、空の pp(end) を避ける
items = add(items, vs.tr("動画を出力する"), vs.tr("Adobe Premiere Pro (XML を読み込んで仕上げる)"), vs.tr("どちらか必須"), has.premiere, d);
[has.ffmpeg, d] = toolOk(cfg.ffmpeg, "-version");
items = add(items, vs.tr("動画を出力する"), vs.tr("ffmpeg (MP4 を直接作る)"), vs.tr("どちらか必須"), has.ffmpeg, ...
    ternary(has.ffmpeg, d, vs.tr("MP4 に音声と字幕を入れられません")));

% --- tex 入力 ---
[okMk, ~] = toolOk("latexmk", "-v");
[okLua, d] = toolOk("lualatex", "--version");
has.latex = okMk && okLua;
items = add(items, vs.tr("tex 入力"), "LaTeX (latexmk + LuaLaTeX)", vs.tr("任意"), has.latex, ...
    ternary(has.latex, d, vs.tr("tex を選んで組版する機能は使えません (PDF は使えます)")));

% --- PowerPoint 入力 ---
try
    winqueryreg("HKEY_CLASSES_ROOT", "PowerPoint.Application\CLSID", "");
    has.powerpoint = true;
catch
    has.powerpoint = false;
end
items = add(items, vs.tr("PowerPoint 入力"), "Microsoft PowerPoint", vs.tr("任意"), has.powerpoint, ...
    ternary(has.powerpoint, vs.tr("インストールされています (pptx を PDF に書き出し、アニメーションを段階に分ける)"), ...
    vs.tr("見つかりません (pptx のノートは読めます。PDF は自分で書き出して同じ名前で置く)")));

% --- LLM (全自動のセリフ・翻訳) ---
has.llmAddon = exist("openAIChat", "file") > 0;
items = add(items, "LLM", vs.tr("LLMs with MATLAB アドオン"), vs.tr("任意"), has.llmAddon, ...
    ternary(has.llmAddon, vs.tr("インストールされています"), vs.tr("全自動のセリフ生成・翻訳の下書きは使えません")));
has.openai = has.llmAddon && strlength(getenv("OPENAI_API_KEY")) > 0;
items = add(items, "LLM", "OpenAI", vs.tr("任意"), has.openai, ...
    ternary(has.openai, vs.tr("API キーが設定されています"), vs.tr("環境変数 OPENAI_API_KEY がありません")));
has.ollama = false; d = vs.tr("Ollama が起動していません");
try                                              % アドオンがなくても、起動しているかは調べて伝える
    r = webread("http://localhost:11434/api/version", weboptions(Timeout=2));
    d = vs.tr("起動しています (version ") + string(r.version) + ")";
    try
        t = webread("http://localhost:11434/api/tags", weboptions(Timeout=2));
        if ~isempty(t.models), d = d + vs.tr("。モデル: ") + strjoin(string({t.models.name}), ", "); end
    catch
    end
    has.ollama = has.llmAddon;
    if ~has.llmAddon, d = d + vs.tr("。LLMs with MATLAB アドオンがないので使えません"); end
catch
end
items = add(items, "LLM", vs.tr("Ollama (ローカル)"), vs.tr("任意"), has.ollama, d);

env = struct(items=items, has=has, ttsCommand=found);   % ttsCommand: 見つけたコマンド (設定が空・使えないときに入れる)
end

function T = add(T, group, name, need, ok, detail)
T(end+1, :) = {group, name, need, ok, string(detail)};
end

function ok = toolboxOk(verName, licName)
ok = ~isempty(ver(verName)) && license("test", licName);
end

function [ok, detail] = toolOk(exe, arg)
% バージョンを表示させて、"version" を含めば使えるとみなす (pdftotext などは終了コード 99 を返すため)
[~, out] = system(sprintf('"%s" %s', exe, arg));
line = regexp(out, '[^\r\n]*[Vv]ersion[^\r\n]*', 'match', 'once');
ok = ~isempty(line);
if ok, detail = strtrim(string(line)); else, detail = vs.tr("見つかりません (") + exe + ")"; end
end

function t = voiceText(V)
ja = V(startsWith(V.language, "ja"), :);
if isempty(ja), t = vs.tr("日本語の音声がありません"); return; end
t = join(ja.name + " (" + ja.gender + ")", ", ");
end

function v = ternary(c, a, b)
if c, v = a; else, v = b; end
end
