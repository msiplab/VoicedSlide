function writeFcpXml(f, clips, cfg, overlays, snd)
% WRITEFCPXML  Premiere Pro 用のタイムラインを FCP7 XML (xmeml version 4) で書き出す
%
%   vs.writeFcpXml("out/presentation.xml", clips, cfg)
%   vs.writeFcpXml("out/presentation.xml", clips, cfg, overlays)
%   vs.writeFcpXml("out/presentation.xml", clips, cfg, overlays, snd)
%
%   V1 にスライド画像、A1 に音声を、開始位置と長さをそろえて配置する。
%   overlays (vs.pointerOverlays の結果) を渡すと、V2 にポインタの透過 PNG を配置する。
%   snd を渡すと、A2 に BGM (snd.bgm: 全体の長さの WAV。"" ならなし)、A3 に効果音
%   (snd.sfx(i): wav, start, dur。フレーム) を配置する (Premiere で動かしたり消したりできる)。

arguments
    f, clips, cfg
    overlays = []
    snd = struct(bgm="", sfx=struct(wav={}, start={}, dur={}))
end

rate  = sprintf("<rate><timebase>%d</timebase><ntsc>FALSE</ntsc></rate>", cfg.fps);
total = clips(end).start + clips(end).dur;
v = ""; a = ""; p = "";
for k = 1:numel(clips)
    c = clips(k);
    v = v + stillItem("v" + k, "fv" + k, c.img, c.start, c.dur, rate, cfg, "");
    a = a + audioItem("a" + k, "fa" + k, c.wav, c.start, c.dur, rate, c.fs, true);
end
a2 = "";
if strlength(snd.bgm) > 0
    a2 = audioItem("bgm", "fbgm", snd.bgm, 0, total, rate, cfg.sampleRate, true);
end
a3 = ""; seen = strings(0, 1);
for i = 1:numel(snd.sfx)
    e = snd.sfx(i);
    sid = "fs" + find([seen; string(e.wav)] == string(e.wav), 1);      % 同じ音は 2 回目から file の id だけ
    a3 = a3 + audioItem("s" + i, sid, e.wav, e.start, e.dur, rate, cfg.sampleRate, ~ismember(string(e.wav), seen));
    seen = unique([seen; string(e.wav)], "stable");
end
for i = 1:numel(overlays)
    o = overlays(i);
    p = p + stillItem("p" + i, "fp" + i, o.png, o.start, o.dur, rate, cfg, ...
        "<alphatype>straight</alphatype>");
end
tracks = "<track>" + newline + v + "</track>";
if strlength(p) > 0
    tracks = tracks + "<track>" + newline + p + "</track>";
end
xml = sprintf(['<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE xmeml>\n' ...
    '<xmeml version="4"><sequence id="seq1"><name>presentation</name>' ...
    '<duration>%d</duration>%s<media><video><format><samplecharacteristics>%s' ...
    '<width>%d</width><height>%d</height><pixelaspectratio>square</pixelaspectratio>' ...
    '</samplecharacteristics></format>\n'], ...
    total, rate, rate, cfg.width, cfg.height) ...
    + tracks + "</video><audio><format><samplecharacteristics>" ...
    + sprintf("<depth>16</depth><samplerate>%d</samplerate>", cfg.sampleRate) ...
    + "</samplecharacteristics></format><track>" + newline + a + "</track>" ...
    + ternary(strlength(a2) > 0 || strlength(a3) > 0, "<track>" + newline + a2 + "</track>", "") ...   % 効果音はいつも A3 (BGM がなければ A2 は空)
    + ternary(strlength(a3) > 0, "<track>" + newline + a3 + "</track>", "") ...
    + "</audio></media></sequence></xmeml>" + newline;
fid = fopen(f, "w", "n", "UTF-8");
if fid < 0, error(vs.tr("ファイルを書き込めません: %s"), f); end
fprintf(fid, "%s", xml);
fclose(fid);
end

function s = audioItem(id, fileId, wav, start, dur, rate, fs, full)
% 音声のクリップ (モノラル 16 bit)。full が false なら、前に書いた file を id だけで指す
[~, n, e] = fileparts(wav);
if full
    file = sprintf(['<file id="%s"><name>%s</name><pathurl>%s</pathurl>%s<duration>%d</duration>' ...
        '<media><audio><samplecharacteristics><depth>16</depth><samplerate>%d</samplerate>' ...
        '</samplecharacteristics><channelcount>1</channelcount></audio></media></file>'], ...
        fileId, xmlEsc(n+e), xmlEsc(vs.toUrl(wav)), rate, dur, fs);
else
    file = sprintf('<file id="%s"/>', fileId);
end
s = sprintf(['<clipitem id="%s"><name>%s</name><duration>%d</duration>%s' ...
    '<start>%d</start><end>%d</end><in>0</in><out>%d</out>%s' ...
    '<sourcetrack><mediatype>audio</mediatype><trackindex>1</trackindex></sourcetrack>' ...
    '</clipitem>\n'], id, xmlEsc(n+e), dur, rate, start, start+dur, dur, file);
end

function v = ternary(c, a, b)
if c, v = a; else, v = b; end
end

function s = stillItem(id, fileId, img, start, dur, rate, cfg, extra)
% 静止画のクリップ
[~, n, e] = fileparts(img);
s = sprintf(['<clipitem id="%s"><name>%s</name><duration>%d</duration>%s' ...
    '<start>%d</start><end>%d</end><in>0</in><out>%d</out>%s' ...
    '<file id="%s"><name>%s</name><pathurl>%s</pathurl>%s' ...
    '<media><video><samplecharacteristics><width>%d</width><height>%d</height>' ...
    '</samplecharacteristics></video></media></file></clipitem>\n'], ...
    id, xmlEsc(n+e), dur, rate, start, start+dur, dur, extra, ...
    fileId, xmlEsc(n+e), xmlEsc(vs.toUrl(img)), rate, cfg.width, cfg.height);
end

function s = xmlEsc(s)
s = replace(string(s), ["&", "<", ">", """"], ["&amp;", "&lt;", "&gt;", "&quot;"]);
end
