function writeSegments(file, G)
% WRITESEGMENTS  録音の区間の表を CSV に保存する (Excel などで直して vs.readSegments で読み込む)
%
%   vs.writeSegments("lecture_segments.csv", G)
%
%   列: slide (スライド番号), start, end (録音の中の秒), text (その区間の文。字幕とポインタに使う),
%       media (録音のファイル), transcript (文字起こしのファイル)
%   行を消すとその区間は使わない。slide を変えると別のスライドに移る。start / end を直すと切り方が変わる。

T = G(:, ["slide", "start", "end", "text", "media", "transcript"]);
T.start = round(T.start, 2); T.end = round(T.end, 2);
writetable(T, file, Encoding="UTF-8", QuoteStrings="all");
end
