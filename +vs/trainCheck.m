function r = trainCheck(x, fs, prompt, cfg)
% TRAINCHECK  学習用の読み上げの 1 文を確かめる (音割れ・声の大きさ・雑音・文の終わりの後の間・読み違い)
%
%   r = vs.trainCheck(x, fs, "読む文", cfg)
%
%   r.ok      : 学習に使ってよいか
%   r.lines   : 結果の文 (◎ 目安どおり / ○ このままで使える (より良くするには…) / ×。マイクのテストとそろえる)
%   r.noiseDb : 雑音 (30 ms の RMS の下から 10% の点。前 0.2 秒・後 0.5 秒と文の間の無音)、r.snr : 声 - 雑音
%               雑音 -60 以下 ◎、-50 より大きいと ×。差 40 以上 ◎、30 未満 ×。-90 より小さいとマイクが雑音を消している
%               (ノイズ抑制、r.suppressed) ので雑音は判定せず ○ で知らせる (部屋の雑音を学習して合成した声に
%               「サー」と乗る・加工された声の癖を学習するおそれ。雑音をソフトで除くと、除いた跡のゆがみも学習するので除かない)
%   r.cer     : 書き起こしとの文字の違いの割合 (PC の中の whisper.cpp があるときだけ。なければ NaN)
%   r.tail    : 話し終えた後の無音の長さ (秒)。0.25 秒より短いと、文の終わりが切れているおそれ (×)
%   書き起こしは PC の中の whisper.cpp だけで行う (音声も文も外に出さない)。

arguments
    x double
    fs (1,1) double
    prompt string
    cfg struct
end
x = x(:);
db = @(v) 20 * log10(max(v, 1e-9));
hop = round(0.03 * fs); nF = floor(numel(x) / hop);
r = struct(ok=false, lines=strings(0, 1), cer=NaN, tail=0, head=0, voiceDb=-Inf, peakDb=db(max(abs(x))), ...
    noiseDb=-Inf, snr=NaN, suppressed=false);
if nF < 10
    r.lines = vs.tr("× 録った音が短すぎます。［● 録る］で、セリフを最後まで読んでください"); return
end
[on, ~, r.noiseDb] = vs.voiceFrames(x, fs);
if ~any(on)
    r.lines = vs.tr("× 声が録れていません。マイクのつなぎ方・ミュート・設定の「マイク」を確かめ、［マイクのテスト］で試してから［● 録る］で録り直してください"); return
end
r.voiceDb = db(sqrt(mean(x(repelem(on, hop)).^2)));
r.head = (find(on, 1) - 1) * hop / fs;
r.tail = (nF - find(on, 1, "last")) * hop / fs;
bad = false; L = strings(0, 1);
if any(abs(x) >= 0.99) || r.peakDb > -1
    L(end+1) = vs.tr("× 音割れがあります。［マイクのテスト］の窓の［入力の音量］を下げるか、マイクから少し離れてから、［● 録る］で録り直してください"); bad = true;
end
if r.voiceDb < -38                                    % micCheck と同じ目安
    L(end+1) = sprintf(vs.tr("× 声が小さすぎます (%.0f dBFS)。マイクを口に近づける (5〜10 cm) か、［マイクのテスト］の窓の［入力の音量］を上げてから、［● 録る］で録り直してください"), r.voiceDb); bad = true;
elseif r.voiceDb < -32
    L(end+1) = sprintf(vs.tr("○ 使えます。声が少し小さいです (%.0f dBFS)。より良くするには、次の文から、マイクを少し近づけてください"), r.voiceDb);
end
r.snr = r.voiceDb - r.noiseDb;
r.suppressed = r.noiseDb < -90;
fixNoise = vs.tr("エアコン・換気扇・PC のファンなど音の出るものを止めるか、静かな部屋に移ってください。マイクを口元 (5〜10 cm) で使うと、声との差が大きくなります");
if r.suppressed
    L(end+1) = sprintf(vs.tr("○ 使えます。ただし、このマイクは雑音を消しています (ノイズ抑制、雑音 %.0f dBFS)。声が加工されるので、学習には向かないことがあります。できれば、雑音を消さないマイク (有線のヘッドセットや USB マイク) にしてください"), r.noiseDb);
elseif r.noiseDb > -50 || r.snr < 30
    L(end+1) = sprintf(vs.tr("× 雑音が大きすぎます (雑音 %.0f dBFS、声との差 %.0f dB。目安は雑音 -60 以下・差 40 以上)。雑音も学習され、合成した声に「サー」と乗ります。%s。それから［● 録る］で録り直してください"), ...
        r.noiseDb, r.snr, fixNoise); bad = true;
elseif r.noiseDb > -60 || r.snr < 40
    L(end+1) = sprintf(vs.tr("○ 使えます。雑音が少しあります (雑音 %.0f dBFS、声との差 %.0f dB)。より良くするには、%s"), r.noiseDb, r.snr, fixNoise);
end
if r.tail < 0.25
    L(end+1) = vs.tr("× 話し終えた後の間がありません (文の終わりが切れているおそれ)。［● 録る］で録り直し、読み終えたら 1 秒ほど黙って、自動で止まるのを待ってください"); bad = true;
end
[exe, model] = slc.findWhisper(cfg);
if exe ~= "" && model ~= ""
    tmp = string(tempname); mkdir(tmp); c = onCleanup(@() rmdir(tmp, "s"));
    w = fullfile(tmp, "take.wav"); audiowrite(w, x, fs);
    c2 = cfg; c2.asrEngine = "whispercpp"; c2.asrLang = "ja";
    try
        T = slc.readTranscript(slc.transcribe(w, c2, tmp));
        hyp = join(T.cues.text, "");
        nrm = @(s) regexprep(lower(string(s)), "[\s、。，．,.！？!?「」『』（）()・]", '');
        a = nrm(prompt); b = nrm(hyp);
        r.cer = editDistance(a, b) / max(1, strlength(a));
        if r.cer > 0.25
            L(end+1) = sprintf(vs.tr("× 書き起こしが読む文と %.0f%% 違います。読み違い・言い直し・読み飛ばしがないように、［● 録る］で録り直してください (英字や数字は、読み替え辞書の読みで読みます)"), 100 * r.cer); bad = true;
        elseif r.cer > 0.10
            L(end+1) = sprintf(vs.tr("○ 使えます。書き起こしが読む文と %.0f%% 違います。同じ読みの別の字のこともあるので、［▶ 聞く］で聞いて、読み違いなら［● 録る］で録り直してください"), 100 * r.cer);
        end
    catch
        L(end+1) = vs.tr("○ 使えます。ただし書き起こしで確かめられませんでした (Whisper が使えません)。［▶ 聞く］で聞いて確かめてください");
    end
end
if ~bad && isempty(L), L = vs.tr("◎ 学習に使えます"); end
r.ok = ~bad; r.lines = L;
end
