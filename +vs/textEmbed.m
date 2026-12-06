function E = textEmbed(texts, cfg)
% TEXTEMBED  文を、意味の近さを比べるためのベクトルにする (Ollama の埋め込みモデル。PC の中で行う)
%
%   E = vs.textEmbed(["文 1"; "文 2"], cfg)     % 行 = 文、長さ 1 に正規化 (E * E' がコサイン類似度)
%
%   cfg.embedModel (既定 "bge-m3"。日本語に対応) を、http://localhost:11434 の Ollama で使う。
%   文は 64 件ずつ送る (送り先は自分の PC の Ollama だけ)。

arguments
    texts string
    cfg struct
end
model = "bge-m3";
if isfield(cfg, "embedModel") && strlength(cfg.embedModel) > 0, model = cfg.embedModel; end
texts = texts(:);
texts(strlength(texts) == 0) = " ";
E = [];
opt = weboptions(MediaType="application/json", Timeout=120);
for a = 1:64:numel(texts)
    b = min(numel(texts), a + 63);
    r = webwrite("http://localhost:11434/api/embed", struct(model=model, input={cellstr(texts(a:b))}), opt);
    e = r.embeddings;
    if iscell(e), e = vertcat(e{:}); end
    if size(e, 1) ~= b - a + 1, e = e'; end
    E = [E; e]; %#ok<AGROW>
end
E = E ./ vecnorm(E, 2, 2);
end
