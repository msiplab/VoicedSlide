function s = trainStatus(job)
% TRAINSTATUS  vs.trainStart で始めた学習の進み具合
%
%   s = vs.trainStatus(job)
%     s.state : "prep" (前処理) / "train" (学習中) / "done" (終わった) / "failed" (失敗) / "stopped" (止めた・止まった)
%     s.step, s.total : 学習のステップ (学習中)。s.eta : 残りの時間の目安 ("mm:ss"。tqdm の表示)
%     s.model : 終わったときのモデル (.safetensors)。s.message : 失敗の理由 (出力の最後の行)
%
%   学習のログ (Data/<名前>/train_s2v.log) は数字の行だけ読む (セリフの文は表示しない)。

s = struct(state="prep", step=0, total=0, eta="", model="", message="");
if isfile(job.done)
    code = strtrim(string(fileread(job.done)));
    out = "";
    if isfile(job.out), out = string(fileread(job.out)); end
    m = regexp(out, 'SBV2_MODEL ([^\r\n]+)', "tokens", "once");
    if code == "stopped"
        s.state = "stopped";
    elseif code == "0" && ~isempty(m) && isfile(strtrim(m{1}))
        s.state = "done"; s.model = strtrim(string(m{1}));
    else
        s.state = "failed";
        L = strtrim(splitlines(out)); L = L(strlength(L) > 0);
        if ~isempty(L), s.message = L(end); end
    end
    return
end
if ~ispc && strlength(job.pid) > 0 && system("kill -0 " + job.pid + " 2> /dev/null") ~= 0
    s.state = "stopped"; return                    % 終わりの印を書かずに止まった (PC の再起動など)
end
lg = fullfile(job.root, "Data", job.name, "train_s2v.log");
if ~isfile(lg), return; end
fid = fopen(lg, "r", "n", "UTF-8");
fseek(fid, 0, "eof"); n = ftell(fid); fseek(fid, max(0, n - 4000), "bof");
tail = string(fread(fid, [1 Inf], "*char")); fclose(fid);
t = regexp(tail, 'Epoch \d+[^|\r\n]*\|[^|\r\n]*\|\s*(\d+)/(\d+) \[[0-9:]+<([0-9:]+)', "tokens");
if isempty(t), return; end
t = t{end};
s.state = "train"; s.step = str2double(t{1}); s.total = str2double(t{2}); s.eta = string(t{3});
end
