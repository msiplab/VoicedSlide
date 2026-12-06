function cfg = loadProject(file)
% LOADPROJECT  project.json から VoicedSlide の設定を読み込む (足りない項目は vs.defaultConfig の既定値)
%
%   cfg = vs.loadProject("project.json")
%   読み方 (相対パスの解決など) は SlideCore の slc.loadProject。知らない項目 (AnimatedSlide だけの項目など) は捨てる。

cfg = slc.loadProject(file, vs.defaultConfig());
end
