function G = readSegments(file)
% READSEGMENTS  録音の区間の表 (vs.writeSegments の CSV) を読む
%
%   G = vs.readSegments("lecture_segments.csv")
%
%   G : table (slide, media, transcript, start, end, text)。スライド・元の並び順のまま

opts = detectImportOptions(file, Encoding="UTF-8", TextType="string", Delimiter=",", ...
    VariableNamingRule="preserve");              % 列名 end (予約語) を変えさせない
opts = setvartype(opts, intersect(["text", "media", "transcript"], opts.VariableNames), "string");
T = readtable(file, opts);
need = ["slide", "start", "end", "media"];
miss = setdiff(need, string(T.Properties.VariableNames));
if ~isempty(miss), error(vs.tr("区間の表に列がありません: %s"), join(miss, ", ")); end
if ~ismember("text", T.Properties.VariableNames), T.text = strings(height(T), 1); end
if ~ismember("transcript", T.Properties.VariableNames), T.transcript = strings(height(T), 1); end
T.text(ismissing(T.text)) = ""; T.transcript(ismissing(T.transcript)) = "";
T = T(~isnan(T.slide) & T.end > T.start, :);
G = T(:, ["slide", "media", "transcript", "start", "end", "text"]);
end
