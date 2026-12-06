function r = appRoot()
% APPROOT  VoicedSlide のフォルダ (resources・MANUAL.md のある所)
%
%   r = vs.appRoot()
%
%   データのファイルはここから引く。MATLAB では +vs の 1 つ上。単独アプリ (tools/buildApp) では置き場所が違うので
%   slc.deployedRoot で探す (resources/logomsiplab.png のあるフォルダ。SlideCore の resources には無いので取り違えない)。

persistent cache
if isempty(cache)
    cache = slc.deployedRoot(fullfile("resources", "logomsiplab.png"), string(fileparts(fileparts(mfilename("fullpath")))));
end
r = cache;
end
