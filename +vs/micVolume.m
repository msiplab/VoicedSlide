function v = micVolume(key, opts)
% MICVOLUME  マイク (入力) の音量を OS から読む / 変える (マイクレベルをアプリから調整する)
%
%   v = vs.micVolume(key)                    % 読む。key は cfg.micName (slc.micDevices の keys。"" = 既定)
%   v = vs.micVolume(key, ChangeDb=12)       % 12 dB 上げる (範囲の端で止める)
%   v = vs.micVolume(key, Scalar=0.8)        % OS の設定の表示で 80% にする
%
%   v.ok     : 読めた / 変えられたか。v.why : 読めない理由
%   v.scalar : OS の設定に出る音量 (0〜1)。v.db : 今の利得 (dB。分からなければ NaN)
%   v.maxDb  : 上げられる上限 (dB)。v.room : 上げられる残り (dB。分からなければ NaN)
%   v.name   : OS での機器の名前
%   Windows: Core Audio (IAudioEndpointVolume。micVolume.ps1 を Windows PowerShell 5.1 で)。MATLAB の機器の名前
%            (DirectSound。末尾の「(Windows DirectSound)」を除く、31 文字で切れることがある) の始まりで、入力の機器を探す
%   Linux  : PulseAudio の既定の入力 (pactl。MATLAB の機器は ALSA の「pulse」「default」なので、どれでも既定の入力)。
%            100% (0 dB) より上には上げない (ソフトで増幅して音割れしやすい)。% と dB は 3 乗の関係 (dB = 60 log10(%/100))
%   macOS  : osascript の input volume (既定の入力だけ。dB は分からない)
%   OS の設定を変える (アプリを閉じても残る)。

arguments
    key string = ""
    opts.ChangeDb (1,1) double = 0
    opts.Scalar (1,1) double = NaN
end
v = struct(ok=false, why="", scalar=NaN, db=NaN, maxDb=NaN, room=NaN, name="");
try
    if ispc
        v = windowsVolume(key, opts, v);
    elseif ismac
        v = macVolume(opts, v);
    else
        v = pulseVolume(opts, v);
    end
catch err
    v.ok = false; v.why = vs.tr("入力の音量を読めませんでした (") + string(err.message) + ")";
end
end

function v = windowsVolume(key, opts, v)
ps1 = fullfile(vs.appRoot(), "+vs", "micVolume.ps1");
out = string(tempname) + ".txt"; c = onCleanup(@() deleteIf(out));
E = listWin(ps1, out, "", "");
k = pickWin(E, key);
if isempty(k), v.why = vs.tr("入力の機器が見つかりません"); return; end
set = "";
if ~isnan(opts.Scalar)
    set = sprintf('-Scalar %.4f', max(0, min(1, opts.Scalar)));
elseif opts.ChangeDb ~= 0
    set = sprintf('-Decibel %.2f', E.db(k) + opts.ChangeDb);
end
if set ~= ""
    E = listWin(ps1, out, E.id(k), set);
    k = find(E.id == E.id(k), 1);
end
v.ok = true; v.scalar = E.scalar(k); v.db = E.db(k); v.maxDb = E.maxDb(k);
v.room = E.maxDb(k) - E.db(k); v.name = E.name(k);
end

function E = listWin(ps1, out, id, set)
% 入力の機器の一覧 (id・既定・音量・範囲・名前)。id と set があれば、その機器を変えてから読む
cmd = string(sprintf('powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%s" -Out "%s"', ps1, out));   % string で (char の + は数の足し算になる)
if id ~= "", cmd = cmd + sprintf(' -Id "%s" %s', id, set); end
[st, msg] = system(cmd);
if st ~= 0, error("vs:micVolume", "%s", strtrim(msg)); end
L = readlines(out, Encoding="UTF-8"); L = L(strlength(L) > 0);
p = split(L, sprintf('\t'), 2); if isrow(p) && numel(L) == 1, p = reshape(p, 1, []); end
E = table(p(:, 1), p(:, 2) == "1", str2double(p(:, 3)), str2double(p(:, 4)), str2double(p(:, 5)), str2double(p(:, 6)), p(:, 7), ...
    VariableNames=["id", "isDefault", "scalar", "db", "minDb", "maxDb", "name"]);
end

function k = pickWin(E, key)
% MATLAB の名前 (DirectSound) から Core Audio の機器を探す。"" か見つからなければ既定の入力
k = [];
if key ~= ""
    stem = strtrim(regexprep(key, '\s*\((Windows DirectSound|Windows WASAPI|WASAPI|DirectSound)\)\s*$', ''));
    k = find(startsWith(E.name, stem) | startsWith(stem, E.name), 1);
end
if isempty(k), k = find(E.isDefault, 1); end
end

function v = pulseVolume(opts, v)
[st, def] = system("pactl get-default-source 2>/dev/null");
if st ~= 0, v.why = vs.tr("PulseAudio (pactl) がありません"); return; end
def = strtrim(string(def));
[pct, db, name] = readPulse(def);
if isnan(pct), v.why = vs.tr("入力の音量を読めませんでした"); return; end
target = NaN;
if ~isnan(opts.Scalar), target = 100 * opts.Scalar;
elseif opts.ChangeDb ~= 0, target = pct * 10^(opts.ChangeDb / 60);
end
if ~isnan(target)
    target = round(max(0, min(max(100, pct), target)));   % 100% より上には上げない (もとから上なら下げるだけ)
    system(sprintf('pactl set-source-volume "%s" %d%%', def, target));
    [pct, db, name] = readPulse(def);
end
v.ok = true; v.scalar = pct / 100; v.db = db; v.maxDb = 0; v.room = max(0, -db); v.name = name;
end

function [pct, db, name] = readPulse(src)
pct = NaN; db = NaN; name = src;
[~, out] = system("LC_ALL=C pactl list sources 2>/dev/null");
blocks = split(string(out), "Source #");
b = blocks(contains(blocks, "Name: " + src + newline));
if isempty(b), return; end
t = regexp(b(1), "\n\s*Volume:[^\n]*?(\d+)%\s*/\s*(-?[\d.]+|-inf) dB", "tokens", "once");
if isempty(t), return; end
pct = str2double(t{1}); db = str2double(t{2}); if t{2} == "-inf", db = -Inf; end
d = regexp(b(1), "Description:\s*([^\n]+)", "tokens", "once");
if ~isempty(d), name = string(strtrim(d{1})); end
end

function v = macVolume(opts, v)
if ~isnan(opts.Scalar)
    system(sprintf('osascript -e "set volume input volume %d"', round(100 * max(0, min(1, opts.Scalar)))));
elseif opts.ChangeDb ~= 0
    [~, s] = system('osascript -e "input volume of (get volume settings)"');
    n = min(100, round(str2double(s) * 10^(opts.ChangeDb / 60)));
    system(sprintf('osascript -e "set volume input volume %d"', n));
end
[st, s] = system('osascript -e "input volume of (get volume settings)"');
if st ~= 0 || isnan(str2double(s)), v.why = vs.tr("入力の音量を読めませんでした"); return; end
v.ok = true; v.scalar = str2double(s) / 100; v.name = vs.tr("システムの既定");
v.room = ternary(v.scalar >= 1, 0, NaN);
end

function deleteIf(f)
if isfile(f), delete(f); end
end

function x = ternary(c, a, b)
if c, x = a; else, x = b; end
end
