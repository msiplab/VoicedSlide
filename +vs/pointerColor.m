function rgb = pointerColor(name)
% POINTERCOLOR  ポインタの色の名前を RGB (0〜1) にする
%
%   rgb = vs.pointerColor("red")
%   名前: "red" (赤) / "orange" (橙: MSIP Lab) / "green" (緑: MSIP Lab) / "blue" (青: MSIP Lab) / "yellow" (黄)

switch string(name)
    case "red",    rgb = [1.00 0.12 0.08];
    case "orange", rgb = [197 90 17] / 255;
    case "green",  rgb = [0 136 85] / 255;
    case "blue",   rgb = [46 117 182] / 255;
    case "yellow", rgb = [1.00 0.82 0.00];
    otherwise,     error(vs.tr("未知の色です: %s (red / orange / green / blue / yellow)"), name);
end
end
