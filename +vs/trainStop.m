function trainStop(job)
% TRAINSTOP  vs.trainStart で始めた学習を止め、途中のデータ (Data/<名前>・model_assets/<名前>) を消す
%
%   vs.trainStop(job)
%
%   途中で止めた学習は使えないので、同じ名前でもう一度始められるように消す。

if ispc
    system(sprintf('taskkill /F /T /FI "WINDOWTITLE eq vstrain_%s*" > nul 2>&1', job.name));
elseif strlength(job.pid) > 0
    system("kill -TERM -- -" + job.pid + " 2> /dev/null");
end
pause(2);
writelines("stopped", job.done);
for d = [fullfile(job.root, "Data", job.name), fullfile(job.root, "model_assets", job.name)]
    if isfolder(d)
        try, rmdir(d, "s"); catch, end           % 書き込み中のファイルが残っても止めた印は残す
    end
end
end
