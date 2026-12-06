function job = trainStart(list, name, epochs, cfg)
% TRAINSTART  学習用の声で Style-Bert-VITS2 (JP-Extra) の学習を裏で始める (アプリは待たない)
%
%   job = vs.trainStart(list, name, epochs, cfg)
%     list   : 学習の一覧 (vs.trainSave が書く samples.list)
%     name   : モデルの名前 (英数字・_・-。Data/<名前> と model_assets/<名前> になる)
%     epochs : 学習の周回数
%   job は vs.trainStatus・vs.trainStop に渡す (name・root・out・done・pid・started・epochs)。
%
%   tools/sbv2_train.py を、アプリとは別のプロセスで動かす (アプリを閉じても続く)。出力は
%   <prefdir>/voicedslide_train/<名前>.out、終わりの戻り値は <名前>.done。すべて PC の中で行う。

arguments
    list string
    name string
    epochs double
    cfg struct
end
if isempty(regexp(name, '^[A-Za-z0-9_-]+$', "once"))
    error("vs:trainName", "%s", vs.tr("モデルの名前は、英数字と _ - だけにしてください"));
end
[root, py] = slc.findSbv2(cfg);
if strlength(root) == 0
    error("vs:noSbv2", "%s", vs.tr("Style-Bert-VITS2 が見つかりません (マニュアルの「講師の声で学習した日本語向けの音声」を見て入れてください)"));
end
if isfolder(fullfile(root, "Data", name)) || isfolder(fullfile(root, "model_assets", name))
    error("vs:trainExists", vs.tr("「%s」という名前のモデル (か学習のデータ) がすでにあります。別の名前にしてください"), name);
end
script = fullfile(vs.appRoot(), "tools", "sbv2_train.py");
jd = fullfile(prefdir, "voicedslide_train");
if ~isfolder(jd), mkdir(jd); end
job = struct(name=name, root=root, out=string(fullfile(jd, name + ".out")), done=string(fullfile(jd, name + ".done")), ...
    pid="", started=datetime("now"), epochs=epochs);
for f = [job.out, job.done], if isfile(f), delete(f); end, end
args = sprintf('"%s" "%s" --root "%s" --list "%s" --name "%s" --epochs %d', py, script, root, list, name, round(epochs));
if ispc
    % 窓の題 vstrain_<名前> で止められるように、最小化した窓で動かす
    bat = fullfile(jd, name + ".cmd");
    writelines(["@echo off", "chcp 65001 > nul", sprintf('%s > "%s" 2>&1', args, job.out), sprintf('echo %%errorlevel%% > "%s"', job.done)], bat);
    system(sprintf('start "vstrain_%s" /min cmd /c "%s"', name, bat));
else
    % 新しいセッション (setsid) で動かし、止めるときはプロセスのまとまりごと止める
    sh = fullfile(jd, name + ".sh");
    writelines(["#!/bin/sh", sprintf('%s > "%s" 2>&1', args, job.out), sprintf('echo $? > "%s"', job.done)], sh);
    [~, pid] = system(sprintf('setsid sh "%s" > /dev/null 2>&1 < /dev/null & echo $!', sh));
    job.pid = strtrim(string(pid));
end
end
