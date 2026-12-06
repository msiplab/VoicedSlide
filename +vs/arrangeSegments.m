function [G, info] = arrangeSegments(U, R, slideText, opts)
% ARRANGESEGMENTS  過去の講義の文を新しいスライドに割り当て、スライドごとの録音の区間を作る (整理)
%
%   [G, info] = vs.arrangeSegments(U, R, slideText)
%   [G, info] = vs.arrangeSegments(U, R, slideText, maxSec=90, minScore=0.2, switchCost=0.3, noneCost=0.15)
%
%   U         : vs.transcriptUnits の文の単位 (src, start, end, text)
%   R         : vs.findRecordings の録音と文字起こしの組
%   slideText : スライドごとの文字 (タイトル + 本文。ノートや \narration があれば足してよい)
%   G         : 区間の表 table (slide, media, transcript, start, end, text)。vs.writeSegments で CSV に
%   info      : 構造体。unit (各文を割り当てたスライド。0 は使わない)、score (その点数)
%
%   1. 文とスライドの文字の重なりを点数にする (vs.textTokens。多くのスライドに出る語ほど軽く)
%   2. 録音の時間の順に、スライドの切り替えに罰点を付けて、点数の合計が最大の割り当てを求める (動的計画法)
%   3. 1 つの文は 1 回だけ使う。どのスライドとも点数が minScore に届かない区間は使わない
%   4. スライドごとに、合計が maxSec 秒を超えたら点数の低い文から外し、残りを録音の順 (録音・時刻) に並べる
%   5. 同じ録音で続いている文はつないで 1 つの区間にする

arguments
    U table
    R table
    slideText string
    opts.maxSec double = 90
    opts.minScore double = 0.2
    opts.switchCost double = 0.3
    opts.noneCost double = 0.15
    opts.smooth double = 0             % 点数を前後の文でならす幅 (文の数)。0 ならならさない
    opts.contiguous logical = false    % 長さをそろえるとき、まとまった区間 (続いた文) を残す
    opts.similarity double = []        % 文 × スライドの意味の近さ (vs.textEmbed のコサイン類似度)。あれば点数に足す
    opts.simWeight double = 1          % 意味の近さの重み
    opts.shown double = []             % 文 × スライド: その文を話していたとき画面に映っていたスライド (0/1。vs.videoSlides)
    opts.shownWeight double = 3        % 映っていたスライドの重み (言葉の重なりの典型的な点数 = 1 に対して)
end

nS = numel(slideText); nU = height(U);
G = table(zeros(0, 1), strings(0, 1), strings(0, 1), zeros(0, 1), zeros(0, 1), strings(0, 1), ...
    VariableNames=["slide", "media", "transcript", "start", "end", "text"]);
info = struct(unit=zeros(nU, 1), score=zeros(nU, 1));
if nS == 0 || nU == 0, return; end

% 1. 点数 (スライド間で珍しい語ほど重く)
TS = arrayfun(@(s) unique(vs.textTokens(s)), slideText(:), UniformOutput=false);
vocab = unique(vertcat(TS{:}));
df = zeros(numel(vocab), 1);
for s = 1:nS, df = df + ismember(vocab, TS{s}); end
idf = log((nS + 1) ./ (df + 0.5));
M = false(numel(vocab), nS);
for s = 1:nS, M(:, s) = ismember(vocab, TS{s}); end
W = M .* idf;                                    % 語 × スライド の重み
score = zeros(nU, nS);
for u = 1:nU
    tu = unique(vs.textTokens(U.text(u)));
    in = ismember(vocab, tu);
    score(u, :) = sum(W(in, :), 1) / sqrt(numel(tu) + 5);
end

% 点数の大きさはスライドの枚数や文の長さで変わるので、典型的な点数 (各文の最高点の 75% 点) で割ってそろえる
top = max(score, [], 2);
s0 = prctile(top(top > 0), 75);
if ~isempty(s0) && s0 > 0, score = score / s0; end

% 意味の近さ: 文ごとに全スライドの中央値を引いて差をはっきりさせ、言葉の重なりと同じ大きさにそろえて足す
if ~isempty(opts.similarity)
    sim = opts.similarity - median(opts.similarity, 2);
    sim(sim < 0) = 0;
    t1 = prctile(max(sim, [], 2), 75);
    if t1 > 0, score = score + opts.simWeight * sim / t1; end
end

% 映っていたスライド: 録画の画面に映っていたスライドは、言葉が合わなくても強い手がかりになる
if ~isempty(opts.shown)
    score = score + opts.shownWeight * opts.shown;
end

% 話の流れ: 同じ録音の前後の文の点数でならす (1 枚の説明は続けて話されるので、1 文だけの偶然の一致を弱める)
if opts.smooth > 0
    for r = unique(U.src)'
        idx = find(U.src == r);
        [~, o] = sort(U.start(idx)); idx = idx(o);
        w = exp(-((-ceil(2 * opts.smooth):ceil(2 * opts.smooth)) / opts.smooth).^2 / 2)';
        sm = conv2(score(idx, :), w, "same") ./ conv2(ones(numel(idx), 1), w, "same");
        score(idx, :) = sm;
    end
end

% 2-3. 録音ごとに、時間の順にスライドを割り当てる。講義では 1 枚の説明がまとまって続くので、
%      スライドが切り替わるたびに opts.switchCost を引き、合計の点数が最大になる並びを動的計画法で求める
%      (状態 0 =「使わない」の点数は minScore)
slide = zeros(nU, 1); best = zeros(nU, 1);
E = [repmat(opts.minScore, nU, 1), score];       % 状態 0..nS の点数
for r = unique(U.src)'
    idx = find(U.src == r);
    [~, o] = sort(U.start(idx)); idx = idx(o);
    n = numel(idx); K = nS + 1;
    V = zeros(n, K); B = zeros(n, K);
    V(1, :) = E(idx(1), :);
    for i = 2:n
        p = V(i-1, :);
        % 前の状態からの移り方: 同じまま (0) / 別のスライドから (switchCost) / 「使わない」との行き来 (noneCost)
        [ms, as] = max(p(2:end)); as = as + 1;          % スライドの中でいちばん良い前の状態
        cand = [p; ...                                   % 同じまま
                repmat(ms - opts.switchCost, 1, K); ...  % いちばん良いスライドから
                repmat(p(1) - opts.noneCost, 1, K)];     % 「使わない」から
        from = [1:K; repmat(as, 1, K); ones(1, K)];
        cand(3, 1) = -Inf;                               % 「使わない」→「使わない」は 1 行目と同じ
        cand(2, 1) = ms - opts.noneCost;                 % スライド →「使わない」
        if K > 2                                         % いちばん良いスライドが自分なら、2 番目から移る
            p2 = p(2:end); p2(as - 1) = -Inf; [ms2, as2] = max(p2);
            cand(2, as) = ms2 - opts.switchCost; from(2, as) = as2 + 1;
        end
        [v, w] = max(cand, [], 1);
        V(i, :) = v + E(idx(i), :);
        B(i, :) = from(sub2ind(size(from), w, 1:K));
    end
    st = zeros(n, 1);
    [~, st(n)] = max(V(n, :));
    for i = n:-1:2, st(i-1) = B(i, st(i)); end
    slide(idx) = st - 1;
    best(idx) = E(sub2ind(size(E), idx, st));
end
info.unit = slide; info.score = best;

% 4. スライドごとに長さをそろえ、録音の順に並べる  5. 続いている文をつなぐ
for s = 1:nS
    idx = find(slide == s);
    if isempty(idx), continue; end
    if opts.contiguous
        keep = contiguousKeep(U, idx, best, opts.maxSec);
    else
        [~, o] = sort(best(idx), "descend"); idx = idx(o);
        dur = cumsum(U.end(idx) - U.start(idx));
        keep = idx(dur <= opts.maxSec | (1:numel(idx))' == 1);
    end
    info.unit(setdiff(idx, keep)) = 0;
    [~, o] = sortrows([U.src(keep), U.start(keep)]); keep = keep(o);
    i = 1;
    while i <= numel(keep)
        j = i;
        while j < numel(keep) && U.src(keep(j+1)) == U.src(keep(j)) && ...
                U.start(keep(j+1)) - U.end(keep(j)) < 1.0 && isNext(U, keep(j), keep(j+1))
            j = j + 1;
        end
        a = keep(i); b = keep(j);
        G(end+1, :) = {s, R.media(U.src(a)), R.transcript(U.src(a)), U.start(a), U.end(b), ...
            joinSentences(U.text(keep(i:j)))}; %#ok<AGROW>
        i = j + 1;
    end
end
end

function t = joinSentences(parts)
% 文をつなぐ。英語と、句点で終わらない文 (句読点のない文字起こし) のあとには空白を入れる
t = parts(1);
for k = 2:numel(parts)
    if all(char(parts(k-1)) < 128) || isempty(regexp(parts(k-1), '[。！？]$', 'once'))
        t = t + " " + parts(k);
    else
        t = t + parts(k);
    end
end
end

function tf = isNext(U, a, b)
% b が同じ録音の中で a のすぐ次の文か
same = find(U.src == U.src(a));
later = same(U.start(same) > U.start(a));
tf = ~isempty(later) && min(U.start(later)) == U.start(b);
end

function keep = contiguousKeep(U, idx, best, maxSec)
% スライドに割り当てた文を、同じ録音の中で続いているまとまり (間に別のスライドの文がない) に分け、
% 点数の合計が高いまとまりから maxSec 秒まで残す。1 つのまとまりが長すぎるときは、
% その中で点数の合計がいちばん高い maxSec 秒の窓を残す
[~, o] = sortrows([U.src(idx), U.start(idx)]); idx = idx(o);
runs = {}; cur = idx(1);
for i = 2:numel(idx)
    a = idx(i-1); b = idx(i);
    same = U.src(a) == U.src(b);
    between = same && any(U.src == U.src(a) & U.start > U.start(a) & U.start < U.start(b));
    if same && ~between
        cur(end+1) = b; %#ok<AGROW>
    else
        runs{end+1} = cur; cur = b; %#ok<AGROW>
    end
end
runs{end+1} = cur;
tot = cellfun(@(r) sum(best(r)), runs);
[~, o] = sort(tot, "descend");
keep = zeros(0, 1); used = 0;
for j = o
    r = runs{j}(:);
    d = U.end(r) - U.start(r);
    if used + sum(d) <= maxSec
        keep = [keep; r]; used = used + sum(d); %#ok<AGROW>
    elseif isempty(keep)                          % 長すぎるまとまり: 点数の合計が最大の窓を残す
        bestSum = -Inf; win = r(1);
        for a = 1:numel(r)
            b = a;
            while b < numel(r) && sum(d(a:b+1)) <= maxSec, b = b + 1; end
            if sum(best(r(a:b))) > bestSum, bestSum = sum(best(r(a:b))); win = r(a:b); end
        end
        keep = win; used = sum(U.end(win) - U.start(win));
    end
    if used >= maxSec * 0.9, break; end
end
end
