function body = llmBody(body)
% LLMBODY  LLM に渡すスライドの本文から、出典・パス・URL を含む行 (画像のクレジットなど) を除く
%
%   body = vs.llmBody(["本文"; "画像: https://..."])   % → "本文"

body = string(body(:));
body = body(~contains(body, ["http://", "https://", "画像：", "画像:"]) & ...
    cellfun(@isempty, regexp(cellstr(body), '[\\/][\w.-]+\.(m|py|png|jpe?g|pdf)(?!\w)', 'once')));
end
