function P = readReference(src, cfg)
% READREFERENCE  参考セリフ (過去の講義のセリフや書き起こし) を読み、短い段落に分ける
%
%   P = vs.readReference("lecture2025.vtt", cfg)   % Zoom の文字起こし (WebVTT)
%   P = vs.readReference("refs", cfg)              % フォルダ内の対応ファイルをすべて読む
%
%   対応する形式
%     .md / .csv : このアプリのセリフ (slc.readScript)。スライドごとのセリフを 1 段落にする
%     .pdf       : tex の \narration を埋め込んだ PDF (slc.readPdfNarration)
%     .vtt / .srt: 字幕・文字起こし。番号と時刻の行を除き、話者名 (「名前: 」) を外す
%     .txt       : 書き起こしなどのテキスト
%   書き起こしは文 (。！？.!?) ごとに分け、日本語は 160 文字、英語は 400 文字ほどの段落にまとめる。
%   「えー」「えっと」などの言いよどみは除く。[*語] などの印は外す (slc.parseMarkers)。
%   P は段落の string 列ベクトル。

arguments
    src string
    cfg struct = vs.defaultConfig()
end

P = strings(0, 1);
if strlength(src) == 0, return; end
if isfolder(src)
    d = dir(fullfile(src, "*.*"));
    d = d(~[d.isdir]);
    [~, ~, ext] = fileparts(string({d.name}));
    d = d(ismember(lower(ext), [".md", ".csv", ".pdf", ".vtt", ".srt", ".txt"]));
    for i = 1:numel(d)
        P = [P; vs.readReference(string(fullfile(d(i).folder, d(i).name)), cfg)]; %#ok<AGROW>
    end
    return
end
if ~isfile(src), error(vs.tr("参考セリフが見つかりません: %s"), src); end

[~, ~, ext] = fileparts(src);
switch lower(ext)
    case {".md", ".csv"}
        S = slc.readScript(src);
        P = [S.text; S.textEn];
    case ".pdf"
        n = pdfinfo(src).NumPages;
        [S, ~, found] = slc.readPdfNarration(src, n, slc.popplerTool(cfg, "pdfdetach"));
        if ~found, error(vs.tr("PDF にセリフが埋め込まれていません: %s"), src); end
        P = [S.text; S.textEn];
    case {".vtt", ".srt"}
        P = chunk(cueLines(readLines(src)));
    otherwise
        P = chunk(readLines(src));
end
for k = 1:numel(P)
    P(k) = slc.parseMarkers(P(k));
end
P = strtrim(P(:));
P = P(strlength(P) > 0);
end

function L = readLines(file)
L = splitlines(slc.readText(file));
L = strtrim(erase(L, char(65279)));      % BOM
end

function L = cueLines(L)
% 字幕の番号・時刻・ヘッダー・NOTE を除き、多くの行に付く話者名を外す
L = L(L ~= "" & ~contains(L, "-->") & ~matches(L, digitsPattern) & ...
    ~startsWith(L, ["WEBVTT", "NOTE", "STYLE", "Kind:", "Language:"]));
L = regexprep(L, '<[^>]*>', '');          % <v 名前> などのタグ
who = strings(size(L));
tok = regexp(L, '^([^:：]{1,40})[:：]\s*', 'tokens', 'once');
has = ~cellfun(@isempty, tok);
who(has) = cellfun(@(t) string(t{1}), tok(has));
names = unique(who(has));
cnt = arrayfun(@(n) sum(who == n), names);
if mean(has) < 0.5                        % 話者名付きの字幕 (Zoom など) でなければ、
    names = names(cnt >= 3);              % 3 行以上に付いているものだけを話者名とみなす
end
for n = names'
    L(who == n) = extractAfter(L(who == n), strlength(n) + 1);
end
L = strtrim(L);
end

function P = chunk(L)
% 言いよどみを除き、文ごとに分けて段落にまとめる
L = L(L ~= "");
L = regexprep(L, "(えー+と?|えっと|あのー+|うーん|ええと)[、,]?\s*", '');
L = regexprep(L, '(?<![A-Za-z])(uh|um|erm)[,.]?\s+', '', 'ignorecase');
units = strings(0, 1);
for k = 1:numel(L)
    s = regexp(L(k), '.*?([。！？!?]|\.(?=\s|$)|$)', 'match');
    units = [units; strtrim(string(s(:)))]; %#ok<AGROW>
end
units = units(strlength(units) > 0);
ascii = mean(cellfun(@(c) all(c < 128), cellstr(units))) > 0.8;
maxLen = 160; sep = "";
if ascii, maxLen = 400; sep = " "; end
P = strings(0, 1); cur = "";
for k = 1:numel(units)
    if strlength(cur) > 0 && strlength(cur) + strlength(units(k)) > maxLen
        P(end+1, 1) = cur; %#ok<AGROW>
        cur = "";
    end
    if strlength(cur) == 0, cur = units(k); else, cur = cur + sep + units(k); end
end
if strlength(cur) > 0, P(end+1, 1) = cur; end
end
