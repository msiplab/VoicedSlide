function U = transcriptUnits(R)
% TRANSCRIPTUNITS  録音の文字起こしを、文ごとの単位 (並べ替えの最小単位) にまとめる
%
%   U = vs.transcriptUnits(R)        % R は vs.findRecordings の結果
%
%   U : table (src, start, end, text)。src は R の行番号、start / end は秒、text は言いよどみを除いた文
%   - 話者名がある文字起こし (Zoom) は、いちばん多く話している人 (講師) の発言だけを使う
%   - 字幕の区切りを文 (。！？.!?) で分け、時刻は文字数の比で割り振る。文の終わり・1 秒以上の間・
%     150 文字 (英語は 300 文字) で 1 単位にする。句点がほとんどない文字起こしでは、字幕の 1 区切りを 1 文とみなす
%   - 「えー」「えっと」「あのー」などは text から除く (音声から除くのは vs.recordingAudio)

arguments
    R table
end

U = table(zeros(0, 1), zeros(0, 1), zeros(0, 1), strings(0, 1), VariableNames=["src", "start", "end", "text"]);
for r = 1:height(R)
    T = slc.readTranscript(R.transcript(r));
    C = T.cues;
    if any(C.speaker ~= "")
        [g, names] = findgroups(C.speaker);
        cnt = splitapply(@numel, C.start, g);
        [~, i] = max(cnt);
        C = C(C.speaker == names(i), :);
    end
    % 字幕の区切りを文の断片に分ける (時刻は文字数の比)。句点がほとんどない文字起こし
    % (このアプリの SRT・句読点なしの Whisper など) では、字幕の 1 区切りを文の終わりとみなす
    punct = mean(~cellfun(@isempty, regexp(cellstr(C.text), '[。！？!?.]\s*$', 'once')));
    cueIsSentence = height(C) > 0 && punct < 0.2;
    ps = []; pe = []; pt = strings(0, 1); endsS = false(0, 1);
    for k = 1:height(C)
        parts = regexp(C.text(k), '.*?([。！？!?]|\.(?=\s|$)|$)', 'match');
        parts = strtrim(string(parts(:)));
        parts = parts(strlength(parts) > 0);
        if isempty(parts), continue; end
        len = strlength(parts); cum = [0; cumsum(len)] / sum(len);
        d = C.end(k) - C.start(k);
        for i = 1:numel(parts)
            ps(end+1, 1) = C.start(k) + cum(i) * d; %#ok<AGROW>
            pe(end+1, 1) = C.start(k) + cum(i+1) * d; %#ok<AGROW>
            pt(end+1, 1) = parts(i); %#ok<AGROW>
            endsS(end+1, 1) = ~isempty(regexp(parts(i), '([。！？!?]|\.)$', 'once')) || ...
                (cueIsSentence && i == numel(parts)); %#ok<AGROW>
        end
    end
    % 断片を単位にまとめる
    ascii = ~isempty(pt) && mean(cellfun(@(c) all(c < 128), cellstr(pt))) > 0.8;
    maxLen = 150; sep = "";
    if ascii, maxLen = 300; sep = " "; end
    cur = ""; cs = NaN; ce = NaN;
    for i = 1:numel(pt)
        if strlength(cur) > 0 && (ps(i) - ce > 1.0 || strlength(cur) + strlength(pt(i)) > maxLen)
            U = addUnit(U, r, cs, ce, cur);
            cur = "";
        end
        if strlength(cur) == 0, cur = pt(i); cs = ps(i); else, cur = cur + sep + pt(i); end
        ce = pe(i);
        if endsS(i)
            U = addUnit(U, r, cs, ce, cur);
            cur = "";
        end
    end
    if strlength(cur) > 0, U = addUnit(U, r, cs, ce, cur); end
end
end

function U = addUnit(U, r, s, e, t)
t = vs.removeFillers(t);
if strlength(t) == 0, return; end
U(end+1, :) = {r, s, e, t};
end
