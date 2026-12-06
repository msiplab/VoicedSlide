function t = textTokens(s)
% TEXTTOKENS  文字の重なりを数えるための語に分ける (参考セリフ・録音の整理で共通)
%
%   t = vs.textTokens("ウェーブレット変換で多重解像度に分ける")   % string 列ベクトル (重複あり)
%
%   英数字は 2 文字以上の単語、それ以外 (かな・漢字など) は 2 文字ずつ。記号と空白は区切り。
%   ひらがなだけの 2 文字 (助詞・語尾) は数えない。

s = slc.normText(join(string(s), " "));
words = regexp(s, '[a-z0-9]{2,}', 'match');
t = string(words(:));
runs = regexp(s, '[^\x00-\x7F\s、。・，．！？「」『』（）()［］【】〜…]+', 'match');
for r = string(runs(:))'
    c = char(r);
    if isscalar(c), continue; end
    kana = c >= char(12353) & c <= char(12447);    % ひらがな (ぁ〜ゟ)
    keep = ~(kana(1:end-1) & kana(2:end));          % ひらがなだけの 2 文字 (助詞・語尾) は数えない
    b = [c(1:end-1)', c(2:end)'];
    t = [t; string(cellstr(b(keep, :)))]; %#ok<AGROW>
end
end
