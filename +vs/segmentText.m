function t = segmentText(G, n)
% SEGMENTTEXT  録音の区間の表から、スライドごとのセリフ (区間の文をつないだもの) を作る
%
%   t = vs.segmentText(G, nSlides)     % string 列ベクトル。区間のないスライドは ""
%
%   つなぎ方は vs.recordingAudio と同じ (英語は空白、日本語はそのまま)。

t = strings(n, 1);
for k = 1:n
    g = G.text(G.slide == k);
    if isempty(g), continue; end
    sep = ""; if all(char(join(g, "")) < 128), sep = " "; end
    t(k) = join(g, sep);
end
end
