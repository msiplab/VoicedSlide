function f = takeFile(cfg, k)
% TAKEFILE  アフレコの吹き込みのファイルの場所 (スライド k)。1.8.1 から共通の部品 slc.takeFile (AnimatedSlide も同じ場所を読む)
%
%   f = vs.takeFile(cfg, k)
%   f.wav / f.clicks / f.prevWav / f.prevClicks  (<cfg.outDir>/takes/slideNN*.wav, *_clicks.csv)

f = slc.takeFile(fullfile(cfg.outDir, "takes"), k);
end
