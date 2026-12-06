function [t, isFiller] = removeFillers(t)
% REMOVEFILLERS  言いよどみ (「えー」「えっと」「あのー」「uh」など) を文から除く
%
%   t = vs.removeFillers("えーと、それでは始めます")    % → "それでは始めます"
%   [~, f] = vs.removeFillers(["えー", "画像"])          % f: 語全体が言いよどみか (語ごとの時刻用)

t = string(t);
pat = '^(えー+と?|えっと|ええと|あのー+|あの|うーん|まあ|uh|um|erm)$';
isFiller = ~cellfun(@isempty, regexp(cellstr(strtrim(regexprep(t, '[、。,.!?！？\s]', ''))), pat, 'once', 'ignorecase'));
isFiller = reshape(isFiller, size(t));
t = regexprep(t, '(えー+と?|えっと|ええと|あのー+|うーん)[、,]?\s*', '');
t = regexprep(t, '(?<![A-Za-z])(uh|um|erm)[,.]?\s+', '', 'ignorecase');
t = strtrim(t);
end
