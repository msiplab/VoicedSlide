function sz = slideSize(c, src)
% SLIDESIZE  合成音声の印の置き場所を決める「スライドの大きさ」(vs.writeVideo・vs.writeHtml が使う)
% 合成音声の印の置き場所を決める「スライドの大きさ」[高さ 幅]: 画像の中でスライドが占める範囲 (c.cb。PDF のページの縦横比)。
% slc.pdfToImages の画像はすでに黒帯込みの 16:9 なので、画像の大きさ (size(src)) では帯が見つからなかった (1.11.3 の直しが効かなかった)
sz = size(src, [1 2]);
if isfield(c, "cb") && numel(c.cb) == 4 && all(c.cb(3:4) > 0), sz = c.cb([4 3]); end
end
