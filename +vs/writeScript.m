function writeScript(file, S)
% WRITESCRIPT  セリフ table を保存する (拡張子 .csv なら CSV、それ以外は Markdown 形式)
%
%   vs.writeScript("script.md", S)
%   vs.writeScript("script.csv", S)
%
%   形式は slc.readScript を参照。Markdown では 1 文ずつ改行して書き、英語は @en の下に書く。
%   CSV ではカンマや引用符を含むセリフは自動で "..." で囲まれる。

[~, ~, ext] = fileparts(file);
if lower(ext) == ".csv"
    T = S(:, ["slide", "text", "textEn", "rate", "padBefore", "padAfter"]);
    T = renamevars(T, "textEn", "text_en");
    writetable(T, file, Encoding="UTF-8", QuoteStrings="minimal");
    return
end

out = ["<!-- VoicedSlide セリフ (# slide 番号 で区切る。@rate / @padBefore / @padAfter で個別設定。"
       "     @en の行から下は英語。[*語] でポインタがその語を指す。[*x,y] は座標 (0〜1)、[*-] はポインタを消す) -->"
       ""];
for k = 1:height(S)
    out(end+1) = "# slide " + S.slide(k); %#ok<AGROW>
    for v = ["rate", "padBefore", "padAfter"]
        if ~isnan(S.(v)(k)), out(end+1) = "@" + v + " " + string(S.(v)(k)); end %#ok<AGROW>
    end
    if strlength(S.text(k)) > 0
        % 文末 (。！？) の後、次が英数字でないところで改行する
        out = [out; splitlines(regexprep(S.text(k), '([。！？])\s*(?=[^\x00-\x7F])', '$1\n'))]; %#ok<AGROW>
    end
    if strlength(S.textEn(k)) > 0
        out(end+1) = "@en"; %#ok<AGROW>
        out = [out; splitlines(regexprep(S.textEn(k), '([.!?])\s+(?=[A-Z\[])', '$1\n'))]; %#ok<AGROW>
    end
    out(end+1) = ""; %#ok<AGROW>
end
fid = fopen(file, "w", "n", "UTF-8");
if fid < 0, error(vs.tr("ファイルを書き込めません: %s"), file); end
fprintf(fid, "%s\n", out);
fclose(fid);
end
