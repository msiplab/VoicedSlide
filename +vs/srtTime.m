function s = srtTime(t)
% SRTTIME  秒を SRT の時刻 "hh:mm:ss,mmm" にする

ms = round(t * 1000);
s = sprintf("%02d:%02d:%02d,%03d", floor(ms/3600000), mod(floor(ms/60000), 60), ...
    mod(floor(ms/1000), 60), mod(ms, 1000));
end
