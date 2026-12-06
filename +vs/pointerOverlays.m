function items = pointerOverlays(clips, cfg, dir)
% POINTEROVERLAYS  Premiere 用に、ポインタを描いた透過 PNG とその配置を作る
%
%   items = vs.pointerOverlays(clips, cfg, "out/pointer")
%
%   ポインタが表示される区間ごとに、動画と同じ大きさの透過 PNG を 1 枚作る。
%   形と色は cfg.pointerShape / cfg.pointerColor (MP4 と同じ。vs.pointerLayer)。
%   (移動やフェードはせず、区間の間は同じ位置に表示する。Premiere 側で調整できる)
%   items(i): png (パス), start, dur (タイムライン上のフレーム)

if isfolder(dir), delete(fullfile(dir, "pointer*.png")); else, mkdir(dir); end
items = repmat(struct(png="", start=0, dur=0), 0, 1);
H = cfg.height; W = cfg.width;
for k = 1:numel(clips)
    ev = clips(k).pointer;
    for i = 1:numel(ev)
        if isnan(ev(i).x), continue; end
        t1 = ev(i).t + ev(i).hold;
        if i < numel(ev), t1 = min(t1, ev(i + 1).t); end
        f0 = round(ev(i).t * cfg.fps);
        f1 = min(round(t1 * cfg.fps), clips(k).dur);
        if f1 <= f0, continue; end
        b = [ev(i).x - 0.03, ev(i).y - 0.03, ev(i).x + 0.03, ev(i).y + 0.03];
        if isfield(ev, "box") && ~isnan(ev(i).box(1)), b = ev(i).box; end
        Q = vs.toPixels([ev(i).x, ev(i).y, 1, b], clips(k).cb);
        L = vs.pointerLayer(struct(px=Q(1), py=Q(2), a=1, box=Q(3:6)), cfg, H, W);
        rgb = zeros(H, W, 3); alpha = zeros(H, W);
        if ~isempty(L.rows)
            rgb(L.rows, L.cols, :) = L.rgb .* ones(size(L.alpha));
            alpha(L.rows, L.cols) = L.alpha;
        end
        png = fullfile(dir, sprintf("pointer%02d_%02d.png", k, i));
        imwrite(im2uint8(rgb), png, Alpha=im2uint8(alpha));
        items(end+1, 1) = struct(png=string(png), start=clips(k).start + f0, dur=f1 - f0); %#ok<AGROW>
    end
end
end
