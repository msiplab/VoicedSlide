function T = trainSentences(S, lang)
% TRAINSENTENCES  セリフを、学習用の読み上げの 1 文ずつに分ける
%
%   T = vs.trainSentences(S, "ja")   % table: slide, text
%
%   セリフ (S の lang の列) を句点・疑問符・感嘆符で文に分け、印 [*…] を除いた読む文にする。
%   4 文字未満の文は除く (読み上げても学習の足しにならない)。同じ文は 1 回だけ。

arguments
    S table
    lang string = "ja"
end
v = slc.langVar(lang);
slide = zeros(0, 1); text = strings(0, 1);
for k = 1:height(S)
    t = strtrim(S.(v)(k));
    if strlength(t) == 0, continue; end
    plain = slc.parseMarkers(t);
    parts = regexp(char(plain), '[^。！？!?]+[。！？!?]?', 'match');
    for p = string(parts)
        p = strtrim(p);
        if strlength(regexprep(p, '[\s、。，．,.！？!?「」]', '')) < 4 || ismember(p, text), continue; end
        slide(end+1, 1) = k; text(end+1, 1) = p; %#ok<AGROW>
    end
end
T = table(slide, text);
end
