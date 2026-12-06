function writePointerCsv(file, clips)
% WRITEPOINTERCSV  clips のポインタのイベントを、ポインタ指定ファイル (手動モード用) に書き出す
%
%   vs.writePointerCsv("pointer.csv", clips)
%
%   半自動・全自動で決まった時刻と位置を書き出し、手動モードで微調整するのに使う。

slide = []; time = []; x = []; y = []; keyword = strings(0, 1); duration = [];
for k = 1:numel(clips)
    for e = clips(k).pointer'
        slide(end+1, 1) = k; %#ok<AGROW>
        time(end+1, 1) = round(e.t, 2); %#ok<AGROW>
        x(end+1, 1) = round(e.x, 3); %#ok<AGROW>
        y(end+1, 1) = round(e.y, 3); %#ok<AGROW>
        if e.kind == "word", kw = e.label; else, kw = ""; end   % 位置が決まった語は参考として残す
        keyword(end+1, 1) = kw; %#ok<AGROW>
        duration(end+1, 1) = e.hold; %#ok<AGROW>
    end
end
writetable(table(slide, time, x, y, keyword, duration), file, ...
    Encoding="UTF-8", QuoteStrings="minimal");
end
