function img = synthBadge(img, cfg, src)
% SYNTHBADGE  画像の右上に「合成音声」の印を描く (講師の声と合成音声が混ざる動画で、合成音声の部分を示す)
%
%   img = vs.synthBadge(img, cfg)
%   img = vs.synthBadge(img, cfg, src)   % src = 元のスライドの画像の [高さ 幅] (slc.fitImage の前)
%
%   文字は cfg.synthBadgeText (空なら音声の言語で「合成音声」/ "Synthetic voice" に、cfg.synthBadgeModel が
%   true (既定) なら使ったモデルの名前 (vs.ttsModelName) を「: 」でつなぐ)。濃い灰色の下地に白 (緑や白の背景でも見える)。
%   Computer Vision Toolbox の insertText を使う (ないときは何も描かない)。日本語の書体は、この PC に
%   あるもの (Yu Gothic・Meiryo・MS Gothic・Noto Sans CJK JP・IPA ゴシックなど) を選ぶ。
%
%   置き場所 (1.11.3。スライドにかぶらないように黒帯に): src を渡し、4:3 のスライドを 16:9 にしたときのように
%   右に黒帯があれば、その帯の上から帯の幅で折り返して置く (スライドに重ねない)。帯が無い (狭い) ときは、字を小さくして
%   右上に置き、幅の 4 割で折り返す。

persistent font
txt = "合成音声";
if isfield(cfg, "audioLang") && cfg.audioLang == "en", txt = "Synthetic voice"; end
if (~isfield(cfg, "synthBadgeModel") || cfg.synthBadgeModel) && isfield(cfg, "ttsEngine")
    txt = txt + ": " + vs.ttsModelName(cfg);      % 使ったモデルも載せる (例: 合成音声: GPT-SoVITS v2ProPlus)
end
if isfield(cfg, "synthBadgeText") && strlength(cfg.synthBadgeText) > 0, txt = cfg.synthBadgeText; end
if exist("insertText", "file") == 0, return; end
if isempty(font)
    f = string(listTrueTypeFonts);
    want = ["Yu Gothic UI", "Yu Gothic", "Meiryo", "MS Gothic", "Noto Sans CJK JP", "Noto Sans JP", ...
        "IPAexGothic", "IPAGothic", "fonts-japanese-gothic", "Hiragino Sans"];
    font = "";
    for w = want
        i = find(startsWith(f, w, IgnoreCase=true), 1);
        if ~isempty(i), font = f(i); break; end
    end
end
if font == "" && any(char(txt) > 127), txt = "TTS"; end     % 日本語の書体がなければ英字にする
[H, W, ~] = size(img);
m = round(H * 0.02);
band = 0;                                                   % 右の黒帯の幅 (slc.fitImage は左右に同じだけ空ける)
if nargin >= 3 && numel(src) >= 2 && all(src(1:2) > 0)
    s = min(W / src(2), H / src(1));
    band = floor((W - round(src(2) * s)) / 2);
end
if band >= round(H * 0.12)                                   % 帯に字が入る (1080 なら 130 px 以上)
    fs = max(10, round(H * 0.019));
    lines = wrapLines(txt, band - 2 * m, fs);
    x = W - band + m; anchor = "LeftTop";
else
    fs = max(10, round(H * 0.02));
    lines = wrapLines(txt, round(W * 0.4), fs);
    x = W - m; anchor = "RightTop";
end
args = {"FontSize", fs, "BoxColor", [32 36 40], "BoxOpacity", 0.8, "TextColor", "white", "AnchorPoint", anchor};   % 濃い灰色 (緑の帯のスライドでも見える)
if font ~= "", args = [args, {"Font", char(font)}]; end
step = round(fs * 1.5);                                     % 行の間隔 (insertText の下地の高さに合わせて、下地を重ねない)
if anchor == "LeftTop"                                      % 帯の中: 下地は帯の幅の 1 枚にそろえ、行ごとの下地は描かない
    pad = round(fs * 0.4);
    img = insertShape(img, "FilledRectangle", [x - pad, m - pad, band - 2 * m + 2 * pad, numel(lines) * step + pad], ...
        Color=[32 36 40], Opacity=0.8);
    args{6} = 0;                                            % BoxOpacity
end
for i = 1:numel(lines)
    img = insertText(img, [x, m + (i - 1) * step], lines(i), args{:});
end
end

function lines = wrapLines(txt, width, fs)
% 幅 width (画素) で折り返す。字の幅は見積もり (全角 = fs、半角 = 0.6 fs)。半角の語の途中では切らない
t = char(txt);
units = strings(0, 1);                  % 折り返してよい単位: 半角の語 (後ろの空白も含む) か、全角の 1 字
i = 1;
while i <= numel(t)
    if t(i) <= 127
        j = i;
        while j <= numel(t) && t(j) <= 127 && t(j) ~= ' ', j = j + 1; end
        while j <= numel(t) && t(j) == ' ', j = j + 1; end
        units(end+1, 1) = string(t(i:j-1)); %#ok<AGROW>
        i = j;
    else
        units(end+1, 1) = string(t(i)); %#ok<AGROW>
        i = i + 1;
    end
end
w = arrayfun(@(u) sum(fs * (0.6 + 0.4 * (char(u) > 127))), units);
lines = strings(0, 1); cur = ""; cw = 0;
for k = 1:numel(units)
    if cw > 0 && cw + w(k) - fs * 0.6 * endsWith(units(k), " ") > width
        lines(end+1, 1) = strip(cur); cur = ""; cw = 0; %#ok<AGROW>
    end
    cur = cur + units(k); cw = cw + w(k);
end
if strlength(strip(cur)) > 0, lines(end+1, 1) = strip(cur); end
end
