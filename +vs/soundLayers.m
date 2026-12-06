function [mix, bgm, sfx, ev] = soundLayers(clips, cfg, voice, opts)
% SOUNDLAYERS  タイムライン (clips) に BGM と効果音を重ねる (MP4 の音声と Premiere の A2・A3)
%
%   [mix, bgm, sfx, ev] = vs.soundLayers(clips, cfg, voice)
%   mix = vs.soundLayers(clip, cfg, voice, Offset=秒, Total=秒, First=k)   % 1 枚だけの試聴 (vs.previewMix)
%   on = vs.soundLayers(cfg, clips) % BGM か効果音を使うか (設定か、セリフの [!名前])
%
%   voice : 全スライドの声をつないだもの (省略すると無音。Premiere 用に BGM と効果音のトラックだけを作るとき)
%   mix   : voice + bgm + sfx (slc.mixAudio)
%   ev    : 効果音を鳴らす所 (name = 音の名前, t = 秒, frame = タイムラインのフレーム)
%   効果音: cfg.sfxTransition (スライドの切り替え。2 枚目から、そのスライドの始め = 前の無音の間) と
%   cfg.sfxPointer (ポインタが出る時刻) に、内蔵の音 (slc.soundEffect) を鳴らす。"off" で鳴らさない。
%   セリフの [!名前] (clips(k).sounds) は、その時刻に内蔵の音か cfg.sfxDir の音 (slc.soundNames) を鳴らす。
%   見つからない名前は鳴らさない (vs.makeTimeline が注意を出す)。
%   BGM: cfg.bgmFile を cfg.bgmLevel にそろえて重ね、話している間は cfg.bgmDuck だけ下げる。
%   Offset・Total は clips(1) の始めが全体の何秒目か・全体の長さ (BGM の位置とフェード)、First は clips(1) が何枚目か
%   (切り替えの効果音は 2 枚目から)。

arguments
    clips
    cfg = []                                     % vs.soundLayers(cfg) のときは無い
    voice = []
    opts.Offset = 0
    opts.Total = NaN
    opts.First = 1
end

if isfield(clips, "sfxPointer")                  % vs.soundLayers(cfg, clips)
    c = clips; clips = [];
    if ~isempty(cfg), clips = cfg; end
    mix = strlength(c.bgmFile) > 0 || c.sfxTransition ~= "off" || c.sfxPointer ~= "off" || ...
        (isfield(clips, "sounds") && any(arrayfun(@(x) ~isempty(x.sounds), clips)));
    return
end
fs = clips(1).fs;
total = clips(end).start + clips(end).dur;
N = round(total / cfg.fps * fs);
if isempty(voice), voice = zeros(N, 1); end

ev = repmat(struct(name="", t=0, frame=0), 0, 1);
for k = 1:numel(clips)
    t0 = clips(k).start / cfg.fps;
    if k + opts.First - 1 > 1 && cfg.sfxTransition ~= "off"
        ev(end + 1, 1) = struct(name=cfg.sfxTransition, t=t0, frame=clips(k).start); %#ok<AGROW>
    end
    if cfg.sfxPointer ~= "off"
        p = clips(k).pointer;
        for i = 1:numel(p)
            if isnan(p(i).x), continue; end
            ev(end + 1, 1) = struct(name=cfg.sfxPointer, t=t0 + p(i).t, frame=clips(k).start + round(p(i).t * cfg.fps)); %#ok<AGROW>
        end
    end
    if isfield(clips, "sounds")
        for i = 1:numel(clips(k).sounds)
            q = clips(k).sounds(i);
            ev(end + 1, 1) = struct(name=q.name, t=t0 + q.t, frame=clips(k).start + round(q.t * cfg.fps)); %#ok<AGROW>
        end
    end
end
snd = containers.Map("KeyType", "char", "ValueType", "any");
keep = true(numel(ev), 1);
for i = 1:numel(ev)
    n = char(ev(i).name);
    if ~isKey(snd, n)
        try
            snd(n) = slc.soundEffect(ev(i).name, fs, Dir=cfg.sfxDir, Ffmpeg=cfg.ffmpeg);
        catch
            snd(n) = [];                         % 見つからない音は鳴らさない
        end
    end
    keep(i) = ~isempty(snd(n));
end
ev = ev(keep);
effects = struct(t={}, y={});
for i = 1:numel(ev), effects(i) = struct(t=ev(i).t, y=snd(char(ev(i).name))); end

song = zeros(0, 1);
if strlength(cfg.bgmFile) > 0, song = slc.readAudio(cfg.bgmFile, fs, cfg.ffmpeg); end
speech = vertcat(clips.speech);
if isempty(speech), speech = zeros(0, 2); end
[mix, bgm, sfx] = slc.mixAudio(voice, fs, Bgm=song, BgmLevel=cfg.bgmLevel, BgmDuck=cfg.bgmDuck, ...
    BgmFade=cfg.bgmFade, BgmLoop=cfg.bgmLoop, Speech=speech, Effects=effects, EffectLevel=cfg.sfxLevel, ...
    Offset=opts.Offset, Total=opts.Total);
end
