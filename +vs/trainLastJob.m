function job = trainLastJob(cfg)
% TRAINLASTJOB  前に vs.trainStart で始めた学習のうち、いちばん新しいもの (アプリを開き直したとき用)
%
%   job = vs.trainLastJob(cfg)   % 無ければ []
%
%   <prefdir>/voicedslide_train/<名前>.out から vs.trainStatus に渡せる job を作り直す。
%   終わって、そのモデルをもう読み上げに使っている (cfg.sbv2Model と同じ) ときと、止めたときは [] を返す。

job = [];
jd = fullfile(prefdir, "voicedslide_train");
d = dir(fullfile(jd, "*.out"));
if isempty(d), return; end
[~, k] = max([d.datenum]);
[~, name] = fileparts(d(k).name);
root = slc.findSbv2(cfg);
if strlength(root) == 0, return; end
j = struct(name=string(name), root=root, out=string(fullfile(jd, name + ".out")), done=string(fullfile(jd, name + ".done")), ...
    pid="", started=datetime(d(k).datenum, ConvertFrom="datenum"), epochs=NaN);
if ~isfile(j.done)
    if ~ispc                                       % 学習中: 止められるように、学習を動かしている sh の番号を探す
        [st, pid] = system(sprintf('pgrep -f "voicedslide_train/%s.sh" | head -1', name));
        if st ~= 0 || strtrim(pid) == "", return; end   % 終わりの印を書かずに止まった
        j.pid = strtrim(string(pid));
    end
    job = j;
    return
end
s = vs.trainStatus(j);
if s.state == "stopped" || (s.state == "done" && s.model == string(cfg.sbv2Model)), return; end
job = j;
end
