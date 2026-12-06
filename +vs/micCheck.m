function r = micCheck(noise, voice, fs)
% MICCHECK  マイクのテスト: 黙った録音 (部屋の雑音) と読んだ録音 (声) から、録音に向いているかを判定する
%
%   r = vs.micCheck(noise, voice, fs)
%
%   noise : 黙っている間の録音 (3 秒ほど。最初の 0.3 秒は使わない)
%   voice : 例文を読んだ録音 (5〜30 秒。話している所が 3 秒より短いと ×)
%   r     : noiseDb (雑音の RMS, dBFS)、voiceDb (声の所の RMS)、peakDb (いちばん大きい所)、snr (声 - 雑音, dB)、
%           clipped (0.99 以上のサンプルがある)、ok (どれも × でない)、lines (結果の文。◎ 目安どおり / ○ このままで録音できる (「より良くするには」を続ける) / × 直さないと向かない)、
%           headline (いちばん効く問題。すべて ◎ なら「◎ このマイクで録音できます」、× がなければ「○ 録音できます (…)」)、fix (その直し方と、次に押すボタン)
%   判定の目安:
%     雑音: -60 dBFS 以下 ◎、-50 より大きいと ×      声: -32〜-12 dBFS ◎、-38 より小さいと ×
%       (動画・学習では levelAudio で -20 dBFS にそろえ、上げるのは 12 dB まで。-30 は困らない)
%     雑音が -90 dBFS より小さい: マイクが黙っている間を消している (ノイズ抑制・ゲート。Bluetooth のヘッドセットなど)。
%       r.suppressed = true。雑音と声と雑音の差は判定せず、○「声が加工されているので学習には向かないことがある」
%     いちばん大きい所: -3 dBFS 以下 ◎、-1 より大きいか 0.99 以上があると × (音割れ)
%     声と雑音の差: 40 dB 以上 ◎、30 dB 未満 ×       声の所 (雑音 +15 dB を超える 30 ms) がなければ ×
%   スペクトル: r.f (Hz)、r.noiseSpec・r.voiceSpec (dB。雑音と声の所の平均。pwelch)
%     電源のハム: 雑音の 50/60 Hz とその倍音 (300 Hz まで) が、周り (±20〜60 Hz) の中央値より 15 dB 以上高いと ○
%     声の帯域: 声の 9〜16 kHz と 1〜4 kHz のエネルギーの比 (r.hfDb)。-25 dB 以上 ◎、-35 dB 未満 ×。
%               本物の声 (内蔵マイク、48 kHz) は -13、合成した声は -13〜-17。Bluetooth のヘッドセット G9 は -38〜-41
%               (高い音が削られて、こもる)、16 kHz に落とした声は -52〜-56。
%               雑音とではなく声どうしで比べる (雑音を消すマイクでも比べられる)。
%               雑音が消されていなければ、9〜16 kHz の声が雑音より 3 dB 未満でも × (r.hfNoiseDb)。fs が 16 kHz 以下なら調べない
%     息の吹かれ (ぱ行など): 声の所で、100 Hz 未満のエネルギーが声の所の中央値より 20 dB 以上跳ね、その 30 ms の
%               半分以上を占める所があると ○ (r.pops に回数)

arguments
    noise double
    voice double
    fs (1,1) double
end
db = @(x) 20 * log10(max(x, 1e-9));
noise = noise(:); voice = voice(:);
n0 = min(numel(noise), round(0.3 * fs)) + 1;
r.noiseDb = db(sqrt(mean(noise(n0:end).^2)));
hop = round(0.03 * fs); nF = floor(numel(voice) / hop);
fr = reshape(voice(1:nF * hop), hop, nF);
e = db(sqrt(mean(fr.^2, 1)));
on = e > r.noiseDb + 15;                          % 声の大きさを測る所 (はっきり声の所)
% 読んだ長さを数える所: 雑音 + 6 dB か、いちばん大きい所 - 35 dB の高い方を超える所。雑音 + 15 dB だけで数えると、
% 雑音が大きい (声との差が 20 dB ほど) とき、子音・文の終わり・小さめの所が落ちて、全部読んでも 2〜3 秒になった
spoken = e > max(r.noiseDb + 6, max(e) - 35);
if ~any(on), on = spoken & e > r.noiseDb + 6; end
r.voiceDb = -Inf;
if any(on), r.voiceDb = db(sqrt(mean(fr(:, on).^2, "all"))); end
r.peakDb = db(max(abs(voice)));
r.clipped = any(abs(voice) >= 0.99);
r.snr = r.voiceDb - r.noiseDb;
% 結果の文: 「◎ / ○ / × 項目: 値 (目安)」に、× / ○ なら直し方を続ける (何を直すかを書く)。
% P は問題 (× と ○) を効く順に並べるための表: 順番・印・見出し・直し方
L = strings(0, 1); P = cell(0, 4);
fixNoise = vs.tr("エアコン・換気扇・PC のファンなど音の出るものを止めるか、静かな部屋に移ってください");
fixNear  = vs.tr("マイクを口に近づけ (5〜10 cm)、口元で使うマイク (有線のヘッドセットなど) にしてください。会議用のスピーカーフォンや PC の内蔵マイクは離れた音を拾うので、雑音が入りやすくなります");
if r.noiseDb < -120 && r.peakDb < -120                % 入力がまったく無い (つながっていない・ミュート)
    r.ok = false;
    r.lines = vs.tr("× 入力が無音です。マイクがつながっているか、ミュートになっていないか、設定の「マイク」で選んだ機器が合っているかを確かめてください");
    r.headline = vs.tr("× マイクの音が入っていません");
    r.fix = vs.tr("マイクのつなぎ方・ミュート・設定の「マイク」を確かめてから、［もう一度テストする］を押してください");
    return
end
r.suppressed = r.noiseDb < -90;                       % 黙っている間がほぼデジタルの無音 = マイクが雑音を消している
if r.suppressed
    f = vs.tr("学習用の声を録るなら、ノイズ抑制のないマイク (有線のヘッドセットや USB マイク) にするか、ヘッドセットのアプリ・OS の設定でノイズ抑制を切ってください。動画の吹き込みにはこのまま使えます");
    L(end+1) = sprintf(vs.tr("○ 部屋の雑音: %.0f dBFS。マイクが雑音を消しています (ノイズ抑制) ので、雑音は判定できません。声も加工されているので、学習には向かないことがあります。"), r.noiseDb) + f;
    P(end+1, :) = {8, "○", vs.tr("マイクが雑音を消しています (ノイズ抑制)"), f};
else
    [m, b] = mark(r.noiseDb <= -60, r.noiseDb > -50);
    L(end+1) = sprintf(vs.tr("%s 部屋の雑音: %.0f dBFS (-60 以下が目安)"), m, r.noiseDb) + tail(m, fixNoise);
    if m ~= "◎", P(end+1, :) = {5, m, ternary(b, vs.tr("部屋の雑音が大きすぎます"), vs.tr("部屋の雑音が少しあります")), fixNoise}; end
end
if ~any(on)
    f = vs.tr("マイクの選択 (設定の「マイク」)・ミュート・入力の音量を確かめてください");
    L(end+1) = vs.tr("× 声が拾えていません。") + f;
    P(end+1, :) = {2, "×", vs.tr("声が拾えていません"), f};
else
    r.voiceSec = nnz(spoken) * hop / fs;
    % 「短すぎます」は、録った長さそのものが短いか、雑音が小さく (差 30 dB 以上) 数え方を信じられるときだけ。
    % 雑音が大きいときは、雑音のほうを直してもらう (読んだのに「短い」と言われると、直しようがない)
    if (numel(voice) / fs < 4) || (r.voiceSec < 3 && r.voiceDb - r.noiseDb >= 30)
        f = vs.tr("例文を最後まで読んでから［読み終えた］を押してください");
        L(end+1) = sprintf(vs.tr("× 読んだ所が短すぎます (%.1f 秒)。"), r.voiceSec) + f;
        P(end+1, :) = {3, "×", vs.tr("読んだ所が短すぎます"), f};
    end
    [m, b] = mark(r.voiceDb >= -32 && r.voiceDb <= -12, r.voiceDb < -38);
    if r.voiceDb > -12
        f = vs.tr("窓の上の［入力の音量］を下げるか、マイクから少し離れてください"); t = ternary(b, vs.tr("声が大きすぎます"), vs.tr("声が少し大きめです"));
    else
        f = vs.tr("マイクを口に近づける (5〜10 cm) か、窓の上の［入力の音量］を上げてください"); t = ternary(b, vs.tr("声が小さすぎます"), vs.tr("声が少し小さめです"));
    end
    L(end+1) = sprintf(vs.tr("%s 声の大きさ: %.0f dBFS (-32〜-12 が目安)"), m, r.voiceDb) + tail(m, f);
    if m ~= "◎", P(end+1, :) = {4, m, t, f}; end
    [m, b] = mark(r.peakDb <= -3 && ~r.clipped, r.peakDb > -1 || r.clipped);
    f = vs.tr("窓の上の［入力の音量］を下げるか、マイクから少し離れてください (音割れした声は学習にも動画にも使えません)");
    L(end+1) = sprintf(vs.tr("%s いちばん大きい所: %.1f dBFS (-3 以下が目安)"), m, r.peakDb) + tail(m, f);
    if m ~= "◎", P(end+1, :) = {1, m, ternary(b, vs.tr("音割れしています"), vs.tr("音割れの手前です")), f}; end
    if r.suppressed
        L(end+1) = vs.tr("－ 声と雑音の差: 判定できません (マイクが雑音を消しているため)");
    else
        [m, b] = mark(r.snr >= 40, r.snr < 30);
        L(end+1) = sprintf(vs.tr("%s 声と雑音の差: %.0f dB (30 以上、できれば 40 以上)"), m, r.snr) + tail(m, fixNear);
        if m ~= "◎", P(end+1, :) = {6, m, ternary(b, vs.tr("声に対して雑音が大きすぎます"), vs.tr("声に対して雑音が少し大きめです")), fixNear}; end
    end
end
[r.f, r.noiseSpec, r.voiceSpec] = spectra(noise(n0:end), fr(:, on), fs);
[hz, hb] = hum(r.f, r.noiseSpec);
if hz > 0
    f = vs.tr("マイクのケーブルを電源のコードから離す、USB の差し込み口を変える、PC を電源から外して (電池で) 試すなどしてください");
    L(end+1) = sprintf(vs.tr("○ 電源のハム (%d Hz とその倍音) が雑音に %.0f dB 出ています。より良くするには、"), hz, hb) + f;
    P(end+1, :) = {9, "○", vs.tr("電源のハム (ブーンという音) が入っています"), f};
end
if fs > 16000 && any(on)
    hf = r.f > 9000 & r.f < min(fs / 2, 16000);       % 16 kHz で録ると 8 kHz より上がない (境目のにじみを除いて 9 kHz から)
    mid = r.f > 1000 & r.f < 4000;
    pw = @(s, k) sum(10.^(s(k) / 10));
    d = 10 * log10(pw(r.voiceSpec, hf) / pw(r.voiceSpec, mid));    % 声どうし (雑音を消すマイクでも比べられる)
    r.hfDb = d;
    r.hfNoiseDb = 10 * log10(pw(r.voiceSpec, hf) / pw(r.noiseSpec, hf));
    [m, b] = mark(d >= -25, d < -35);
    if ~r.suppressed && r.hfNoiseDb < 3, m = "×"; b = true; end   % 高い所は雑音だけ
    f = vs.tr("学習用の声を録るなら、有線のマイク (USB か、PC のマイク端子につなぐもの) にしてください。Bluetooth のヘッドセットなどは高い音を削るので、声がこもり、学習した声もこもります。動画の吹き込みには、このままでも使えます");
    L(end+1) = sprintf(vs.tr("%s 声の高い音 (8 kHz より上): 声の中ほど (1〜4 kHz) より %.0f dB (-25 より上が目安)"), m, d) + tail(m, f);
    if m ~= "◎", P(end+1, :) = {7, m, ternary(b, vs.tr("高い音が削られています (声がこもります)"), vs.tr("高い音が少なめです")), f}; end
end
r.pops = pops(voice, fs, fr, on);
if r.pops > 0
    f = vs.tr("マイクを口の正面から少し横にずらすか、ポップガード (マイクの前の網) を使ってください");
    L(end+1) = sprintf(vs.tr("○ 息の吹かれ (ぱ行などでマイクに息が当たる音) が %d 回あります。より良くするには、"), r.pops) + f;
    P(end+1, :) = {10, "○", vs.tr("マイクに息が当たっています"), f};
end
r.lines = L;
r.ok = ~any(string(P(:, 2)) == "×");
% いちばん効く問題 (× を先に、同じ印なら効く順) を見出しと直し方にする
if isempty(P)
    r.headline = vs.tr("◎ このマイクで録音できます");
    r.fix = vs.tr("［閉じる］で終わります。");
else
    key = double(string(P(:, 2)) ~= "×") * 100 + cell2mat(P(:, 1));
    [~, k] = min(key);
    r.headline = P{k, 2} + " " + P{k, 3};
    r.fix = P{k, 4} + vs.tr("。それから［もう一度テストする］を押してください");
    if r.ok                                           % ○: 録音はできる。直し方は「より良くするには」として添える
        r.headline = vs.tr("○ 録音できます (") + P{k, 3} + ")";
        r.fix = vs.tr("より良くするには: ") + P{k, 4} + "。";
    end
end
end

function t = tail(m, fix)
% × の行に直し方を、○ の行に「より良くするには」を続ける
t = ""; if m == "×", t = "。" + fix; elseif m == "○", t = vs.tr("。より良くするには、") + fix; end
end

function v = ternary(c, a, b)
if c, v = a; else, v = b; end
end

function n = pops(voice, fs, fr, on)
% 100 Hz 未満のエネルギーが急に跳ねる 30 ms の数 (続いた所は 1 回)
n = 0;
if nnz(on) < 5, return; end
[b, a] = butter(4, 100 / (fs / 2));
lo = filter(b, a, voice);
hop = size(fr, 1);
lf = reshape(lo(1:numel(fr)), hop, []);
eL = 10 * log10(mean(lf.^2, 1) + 1e-20); eA = 10 * log10(mean(fr.^2, 1) + 1e-20);
hit = on & eL > median(eL(on)) + 20 & eL > eA - 3;
n = nnz(diff([false, hit]) == 1);
end

function [f, sn, sv] = spectra(noise, vf, fs)
% 雑音と声の所の平均のスペクトル (dB)。窓 2048 点 (fs 48 kHz で 23 Hz 刻み)
nf = 2048;
[pn, f] = pwelch(noise, hann(nf), nf / 2, nf, fs);
if isempty(vf), pv = nan(size(pn)); else, pv = pwelch(vf(:), hann(nf), nf / 2, nf, fs); end
sn = 10 * log10(pn + 1e-20); sv = 10 * log10(pv + 1e-20);
end

function [hz, best] = hum(f, s)
% 50/60 Hz とその倍音の、周りより高い分 (いちばん大きい所)
hz = 0; best = 0;
for base = [50 60]
    for k = 1:floor(300 / base)
        [~, i] = min(abs(f - k * base));
        near = abs(f - k * base) >= 20 & abs(f - k * base) <= 60;
        d = s(i) - median(s(near));
        if d >= 15 && d > best, best = d; hz = base; end
    end
end
end

function [m, bad] = mark(good, bad)
if good, m = "◎"; elseif bad, m = "×"; else, m = "○"; end
end
