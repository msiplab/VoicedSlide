function name = ttsModelName(cfg)
% TTSMODELNAME  使っている音声合成の名前 (合成音声の印に載せる)
%
%   name = vs.ttsModelName(cfg)   % 例: "GPT-SoVITS v2ProPlus" / "Style-Bert-VITS2 JP-Extra" / "Open JTalk" / "Microsoft Ichiro" / "Google Cloud"

switch cfg.ttsEngine
    case {"windows", "winrt"}
        v = string(cfg.voice);
        v = regexprep(v, '\s*(Desktop|- Japanese.*|\(.*\))\s*$', '');   % 「Microsoft Haruka Desktop」などを短く
        name = v;
        if strlength(name) == 0, name = vs.tr("Windows 音声合成"); end
    case "microsoft", name = "Microsoft Azure";
    case "google",    name = "Google Cloud";
    case "sovits",    name = "GPT-SoVITS " + string(cfg.sovitsVersion);
    case "sbv2",      name = "Style-Bert-VITS2 JP-Extra";
    case "pyopenjtalk", name = slc.ojtCredit(cfg);           % 声 (Mei / M001) と CC BY 3.0 の表示 (表示義務)
    case "kokoro"
        v = "af_heart"; if isfield(cfg, "kokoroVoice") && strlength(cfg.kokoroVoice) > 0, v = string(cfg.kokoroVoice); end
        name = "Kokoro-82M (" + v + ")";
    case "command"
        exe = regexp(strtrim(string(cfg.ttsCommand)), '^"?([^"\s]+)', 'tokens', 'once');
        name = vs.tr("外部コマンド");
        if ~isempty(exe)
            [~, b] = fileparts(exe{1});
            known = struct(say="macOS say", open_jtalk="Open JTalk", espeak_ng="eSpeak NG", espeak="eSpeak");
            k = matlab.lang.makeValidName(lower(b));
            if isfield(known, k), name = known.(k); else, name = string(b); end
        end
    otherwise, name = string(cfg.ttsEngine);
end
end
