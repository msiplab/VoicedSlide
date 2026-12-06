function u = toUrl(p)
% TOURL  ファイルパスを FCP7 XML の pathurl (file://localhost/...) にする
%
%   u = vs.toUrl("C:\My Drive\a.png")   % → "file://localhost/C:/My%20Drive/a.png"
%
%   英数字と - _ . ~ / : 以外は UTF-8 でパーセントエンコードする (空白・日本語対応)。

p = replace(string(p), "\", "/");
b = unicode2native(char(p), "UTF-8");
keep = (b >= '0' & b <= '9') | (b >= 'A' & b <= 'Z') | (b >= 'a' & b <= 'z') | ...
    ismember(b, uint8('-_.~/:'));
parts = strings(1, numel(b));
parts(keep) = string(num2cell(char(b(keep))));
parts(~keep) = compose("%%%02X", b(~keep));
p = join(parts, "");
if startsWith(p, "/"), u = "file://localhost" + p;
else,                  u = "file://localhost/" + p; end
end
