function [y, clicks, found] = takeAudio(cfg, k)
% TAKEAUDIO  アフレコで吹き込んだスライド k の音声を、動画に使える形にして返す (1.8.1 から共通の部品 slc.takeAudio を呼ぶだけ)
%
%   [y, clicks, found] = vs.takeAudio(cfg, k)
%
%   y      : cfg.sampleRate のモノラル列ベクトル (吹き込みがなければ空)
%   clicks : 録音中のクリック [時刻 (y の先頭からの秒), x, y]。切り取った無音の分をずらし、y の範囲に収める
%   found  : 吹き込みがあったか

[y, clicks, found] = slc.takeAudio(fullfile(cfg.outDir, "takes"), k, cfg.sampleRate);
end
