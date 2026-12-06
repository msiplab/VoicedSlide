function v = version()
% VERSION  VoicedSlide のバージョン
%
%   v = vs.version()    % 例: "1.1.1 (2026-10-12)"
%   変更を公開するたびに上げる (大きな機能追加で 2 番目、修正で 3 番目)。
%   上げたら、README.md・MANUAL.md の冒頭とチュートリアル (docs/tutorial/voicedslide-tutorial.tex の \date) も
%   同じ表記にし、CHANGELOG.md に変更点を書く (tests/tVs.m の docVersion で確かめる)。

v = "1.17.0 (2026-12-06)";
end
