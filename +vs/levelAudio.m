function x = levelAudio(x, fs)
% LEVELAUDIO  話している部分の音量をそろえ、端をフェードする (1.8.1 から共通の部品 slc.levelAudio を呼ぶだけ)
%
%   x = vs.levelAudio(x, fs)

x = slc.levelAudio(x, fs);
end
