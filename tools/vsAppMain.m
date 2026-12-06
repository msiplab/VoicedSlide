function vsAppMain(varargin)
% VSAPPMAIN  単独アプリ (tools/buildApp) の入口。VoicedSlideApp を開き、窓がすべて閉じるまで待つ
%
%   VoicedSlide.exe                    % 空の状態で開く
%   VoicedSlide.exe slides.pdf         % PDF (.tex / .pptx も) を開く
%
%   画面の言語を変えるとアプリは窓を作り直すので、最初の窓だけでなく、窓が 1 つも無くなるまで待つ。

app = VoicedSlideApp(varargin{:}); %#ok<NASGU>
if ~isdeployed, return; end
while true
    f = findall(groot, "Type", "figure");
    if isempty(f), break; end
    waitfor(f(1));
end
end
