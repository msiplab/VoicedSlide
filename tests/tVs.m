classdef tVs < matlab.unittest.TestCase
    % TS2V  +vs の純粋な関数の単体テスト
    %
    %   runtests("tests/tVs.m")

    properties
        Dir
    end

    methods (TestClassSetup)
        function addPath(tc)
            root = fileparts(fileparts(mfilename("fullpath")));
            tc.applyFixture(matlab.unittest.fixtures.PathFixture(root));
            vsSetup(Quiet=true);                                  % SlideCore (+slc)
        end
    end

    methods (TestMethodSetup)
        function makeTempDir(tc)
            f = tc.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            tc.Dir = string(f.Folder);
        end
        function japaneseUi(tc)
            % テストは日本語の文で確かめる (この PC の画面の言語が英語でも)
            prev = slc.uiLang(); slc.uiLang("ja");
            tc.addTeardown(@() slc.uiLang(prev));
        end
    end

    methods (Test)
        function slideCoreOnPath(tc)
            % 版の違う SlideCore がパスにあると知らせ、自分の SlideCore (隣・同梱) を先に置いて使う (2026-10-24。
            % 2 つのアプリのツールボックスを両方入れると、+slc が 2 つパスに乗る)。版が足りないときに止める所は、
            % 自分の SlideCore が見つからないときだけ通るので、ここでは試さない
            real = slc.version();
            d = string(tempname); mkdir(fullfile(d, "+slc"));
            c = onCleanup(@() removeFakeCore(d)); %#ok<NASGU>
            fakeCore(d, "0.1.0");
            tc.verifyEqual(slc.version(), "0.1.0 (2026-01-01)", "試しの古い SlideCore が先にある");
            tc.verifyWarning(@() vsSetup(Quiet=true), "vs:multipleSlideCore");
            tc.verifyEqual(slc.version(), real, "起動の処理が自分の SlideCore を先に置く");
            rmpath(d); clear("slc.version");
            tc.verifyWarningFree(@() vsSetup(Quiet=true), "SlideCore が 1 つなら何も言わない");
        end

        function markdownRoundTrip(tc)
            S = slc.emptyScript(3);
            S.text = ["一文目です。二文目では[*ウェーブレット変換]を説明します。"; ""; "MATLAB と Python。[*0.5,0.25]右の図。[*-]"];
            S.rate(1) = 1.1; S.padBefore(3) = 0;
            f = fullfile(tc.Dir, "rt.md");
            vs.writeScript(f, S);
            tc.verifyEqual(slc.readScript(f, 3), S);
        end

        function scriptRoundTrip(tc)
            S = slc.emptyScript(2);
            S.text = ["カンマ, を含む"; "引用符""を含む"];
            S.padAfter(2) = 2;
            f = fullfile(tc.Dir, "rt.csv");
            vs.writeScript(f, S);
            tc.verifyEqual(slc.readScript(f, 2), S);
        end

        function padSpeechFrames(tc)
            fs = 48000; fps = 30;
            [y, durF, sp] = vs.padSpeech(ones(48000, 1), 0.5, 1.0, fs, fps, 3);
            tc.verifyEqual(durF, 75);                     % 2.5 秒
            tc.verifyEqual(numel(y), 75 * 1600);
            tc.verifyEqual(sp, [0.5, 1.5]);
            [~, durF] = vs.padSpeech(ones(100, 1), 0, 0, fs, fps, 3);
            tc.verifyEqual(durF, 1);                      % 端数はフレーム境界まで延長
            [y, durF, sp] = vs.padSpeech(zeros(0, 1), 0.5, 1.0, fs, fps, 3);
            tc.verifyEqual(durF, 90);
            tc.verifyEqual(numel(y), 90 * 1600);
            tc.verifyEmpty(sp);
        end

        function subtitleSplit(tc)
            p = vs.splitSubtitle("本日は概要です。まず市場！次に、競合、そして価格です", 8);
            tc.verifyEqual(p, ["本日は概要です"; "まず市場！"; "次に、競合、"; "そして価格です"]);
            p = vs.splitSubtitle("あいうえおかきくけこさしす", 5);
            tc.verifyEqual(p, ["あいうえお"; "かきくけこ"; "さしす"]);
            tc.verifyEmpty(vs.splitSubtitle("", 10));
        end

        function srt(tc)
            tc.verifyEqual(vs.srtTime(3723.4567), "01:02:03,457");
            clips = struct(text={"前半です。後半です。", ""}, speech={[1 3], []});
            f = fullfile(tc.Dir, "a.srt");
            vs.writeSrt(f, clips, 40);
            txt = fileread(f, Encoding="UTF-8");
            tc.verifyEqual(string(txt), sprintf( ...
                "1\n00:00:01,000 --> 00:00:02,000\n前半です\n\n2\n00:00:02,000 --> 00:00:03,000\n後半です\n\n"));
        end

        function url(tc)
            tc.verifyEqual(vs.toUrl("C:\My Drive\a-1.png"), ...
                "file://localhost/C:/My%20Drive/a-1.png");
            tc.verifyEqual(vs.toUrl("C:\あ.png"), "file://localhost/C:/%E3%81%82.png");
        end

        function xmlParses(tc)
            cfg = vs.defaultConfig();
            p = @(varargin) string(fullfile("C:", varargin{:}));   % Windows 以外では \ で区切られないため
            clips = struct(img={p("a b", "s&1.png"); p("x", "s2.png")}, wav={p("a b", "1.wav"); p("x", "2.wav")}, ...
                start={0; 75}, dur={75; 90}, fs={48000; 48000}, text={"a"; ""}, speech={[0.5 1.5]; []});
            f = fullfile(tc.Dir, "p.xml");
            vs.writeFcpXml(f, clips, cfg);
            x = readstruct(f, FileType="xml");
            tc.verifyEqual(x.sequence.duration, 165);
            items = x.sequence.media.video.track.clipitem;
            tc.verifyEqual([items.start], [0 75]);
            tc.verifyEqual(items(1).file.name, "s&1.png");
        end

        function draft(tc)
            t = vs.draftScript("画像復元", ["・劣化モデル", "22.2 dB）", "：続きの行", "1. 逆フィルタ"], 3);
            tc.verifyEqual(t, "このスライドでは、[*画像復元]について説明します。[*劣化モデル]。[*逆フィルタ]。");
            tc.verifyEqual(vs.draftScript("講義名", strings(0, 1), 1), "本日は「講義名」についてお話しします。");
        end

        function pointerTrackFrames(tc)
            ev = struct(t={0.5; 1.0; 3.0}, x={0.2; 0.8; NaN}, y={0.5; 0.5; NaN}, hold={2; 1; 1}, ...
                label={"a"; "b"; "-"}, kind={"word"; "word"; "hide"});
            P = vs.pointerTrack(ev, 120, 30);
            tc.verifyEqual(P(1:15, 3), zeros(15, 1));             % 0.5 秒までは非表示
            tc.verifyEqual(P(25, 1:2), [0.2 0.5]);                % 1 個目の位置
            tc.verifyEqual(P(31, 1), 0.2, AbsTol=1e-12);          % 移動開始
            tc.verifyEqual(P(45, 1:3), [0.8 0.5 1], AbsTol=1e-12); % 移動後
            tc.verifyEqual(P(61:end, 3), zeros(60, 1));           % hold 切れ後は消える
        end

        function pointerImageBlend(tc)
            img = zeros(100, 100, 3, "uint8");
            out = vs.drawPointer(img, 50, 50, 1, vs.pointerSprite(10));
            tc.verifyGreaterThan(out(50, 50, 1), uint8(200));
            tc.verifyEqual(out(1, 1, :), img(1, 1, :));
            out = vs.drawPointer(img, 1, 1, 1, vs.pointerSprite(10));   % 端でもエラーにならない
            tc.verifyGreaterThan(out(1, 1, 1), uint8(0));
        end

        function pointerShapes(tc)
            % どの形・色でも、指す語のまわりに描かれ、離れた場所は変わらない
            img = 255 * ones(400, 600, 3, "uint8");
            cfg = vs.defaultConfig();
            st = struct(px=300, py=215, a=1, box=[250 180 350 210]);
            for sh = ["dot", "ring", "underline", "arrow", "spotlight"]
                cfg.pointerShape = sh; cfg.pointerColor = "blue";
                J = vs.drawPointerShape(img, st, cfg);
                changed = any(J ~= img, 3);
                tc.verifyTrue(any(changed(:)), sh);
                [r, c] = find(changed);
                if sh == "spotlight"
                    tc.verifyLessThan(J(5, 5, 1), uint8(200), sh);        % 遠くは暗くなる
                    tc.verifyEqual(J(195, 300, :), img(195, 300, :), sh);  % 語のところは明るいまま
                else
                    tc.verifyEqual(J(5, 5, :), img(5, 5, :), sh);          % 遠くは変わらない
                    tc.verifyLessThan(abs(mean(c) - 300), 120, sh);       % 語の近くに描かれる
                    tc.verifyLessThan(abs(mean(r) - 200), 120, sh);
                end
            end
            st.a = 0;
            tc.verifyEqual(vs.drawPointerShape(img, st, cfg), img);   % 不透明度 0
            P = vs.pointerTrack(struct(t={0}, x={0.5}, y={0.5}, hold={1}, label={"a"}, kind={"xy"}, ...
                box={[0.4 0.45 0.6 0.5]}), 30, 30);
            tc.verifyEqual(P(15, 4:7), [0.4 0.45 0.6 0.5]);                       % 矩形も時系列に入る
        end

        function bilingualMarkdown(tc)
            f = fullfile(tc.Dir, "b.md");
            writeText(f, ["# slide 1"; "本日は概要です。"; "@en"; "Today we give an overview."; ...
                "It has two parts."; "# slide 2"; "@en"; "English only."; "@ja"; "日本語も。"]);
            S = slc.readScript(f);
            tc.verifyEqual(S.text, ["本日は概要です。"; "日本語も。"]);
            tc.verifyEqual(S.textEn, ["Today we give an overview. It has two parts."; "English only."]);
            g = fullfile(tc.Dir, "b2.md");
            vs.writeScript(g, S);
            tc.verifyEqual(slc.readScript(g, 2), S);
            h = fullfile(tc.Dir, "b.csv");
            vs.writeScript(h, S);
            tc.verifyEqual(slc.readScript(h, 2), S);
        end

        function englishSubtitles(tc)
            p = vs.splitSubtitle("First sentence here. Second one, which is rather long and keeps going on.", 30, "en");
            tc.verifyEqual(p, ["First sentence here."; "Second one,"; "which is rather long and keeps"; "going on."]);
            clips = struct(text={"日本語です。"}, texts={struct(ja="日本語です。", en="")}, speech={[1 2]});
            f = fullfile(tc.Dir, "e.srt");
            tc.verifyEqual(vs.writeSrt(f, clips, 80, "en"), 1);        % 英語のセリフがない
            clips(1).texts.en = "This is English.";
            tc.verifyEqual(vs.writeSrt(f, clips, 80, "en"), 0);
            tc.verifyTrue(contains(string(fileread(f, Encoding="UTF-8")), "This is English."));
        end

        function englishMarkersAndDraft(tc)
            body = ["Image restoration"; "Degradation model and noise"; "Summary"];
            t = slc.autoMarkers("First, we review the degradation model. Then, a summary.", body);
            tc.verifyEqual(t, "First, we review the [*degradation model]. Then, a [*summary].");
            t = vs.draftScript("Image restoration", ["- Degradation model", "1. Inverse filter"], 3, "", "en");
            tc.verifyEqual(t, "This slide covers [*Image restoration]. [*Degradation model]. [*Inverse filter].");
            t = vs.cleanNarration("One sentence. Two sentence. Three sentence.", "", 30, "en");
            tc.verifyEqual(t, "One sentence. Two sentence.");
        end

        function dataFolders(tc)
            % データのファイルは vs.appRoot / slc.coreRoot から引く (単独アプリでは場所が違う)
            tc.verifyTrue(isfile(fullfile(vs.appRoot(), "resources", "i18n_en.csv")));
            tc.verifyTrue(isfile(fullfile(vs.appRoot(), "+vs", "micVolume.ps1")));
            tc.verifyTrue(isfile(fullfile(slc.coreRoot(), "+slc", "winrtTts.ps1")));
        end

        function projectBesidePdf(tc)
            % TeX・PDF を開くと、横の <名前>_project.json の設定を読む (1.6.1。前は読まず、英語版のチュートリアルの
            % 設定が効かなかった)。セリフが英語だけなら、英語を編集する
            [st, ~] = system("latexmk -v");
            tc.assumeEqual(st, 0, "latexmk がありません");
            root = fileparts(fileparts(mfilename("fullpath")));
            copyfile(fullfile(root, "templates", "voicedslide-template-en.tex"), tc.Dir);
            cfg = vs.defaultConfig(); cfg.audioLang = "en"; cfg.subLangs = "en";
            cfg.outDir = fullfile(tc.Dir, "voicedslide-template-en_out");   % 既定は <今のフォルダ>/out (前はここに画像が出て tests/out ができた)
            pj = fullfile(tc.Dir, "voicedslide-template-en_project.json");
            slc.saveProject(pj, cfg);
            app = VoicedSlideApp(fullfile(tc.Dir, "voicedslide-template-en.tex"));
            fig = findall(groot, "Type", "figure", "-regexp", "Name", "^VoicedSlide \d");
            tc.addTeardown(@() delete(fig));
            log = string(findobj(fig(1), "Type", "uitextarea", "-function", @(h) any(contains(string(h.Value), "プロジェクトを読みました"))).Value);
            tc.verifyTrue(any(contains(log, pj)), "プロジェクトを読んでいない");
            tc.verifyEqual(string(findobj(fig(1), Tag="editLang").Value), "en");
            dd = findall(fig(1), "Type", "uidropdown");
            aud = dd(arrayfun(@(h) isequal(string(h.ItemsData), ["ja" "en"]) && contains(string(h.Items{1}), "セリフの日本語を読む"), dd));
            tc.verifyEqual(string(aud(1).Value), "en");
            delete(app);
        end

        function templatesRead(tc)
            % ひな形 (templates/): セリフが読めること。TeX は写した先 (latexmkrc の無いフォルダ) でも組版して読めること
            root = fileparts(fileparts(mfilename("fullpath")));
            S = slc.readScript(fullfile(root, "templates", "template_script.md"), 4);
            tc.verifyEqual(sum(S.text ~= ""), 4);
            tc.verifyEqual(sum(S.textEn ~= ""), 3);
            tc.verifyEqual(S.rate(3), 1.1);
            tc.verifyEqual(S.padAfter(4), 2);
            tc.verifyFalse(any(contains(S.text, "<!--")), "注釈はセリフに入らない");
            Se = slc.readScript(fullfile(root, "templates", "template_script_en.md"), 4);   % 英語版: 各スライドの始めに @en
            tc.verifyEqual(sum(Se.textEn ~= ""), 4);
            tc.verifyEqual(Se.rate(3), 1.1);
            tc.verifyEqual(Se.padAfter(4), 2);
            [st, ~] = system("latexmk -v");
            tc.assumeEqual(st, 0, "latexmk がありません");
            copyfile(fullfile(root, "templates", "voicedslide-template.tex"), tc.Dir);
            pdf = slc.compileTex(fullfile(tc.Dir, "voicedslide-template.tex"));
            n = pdfinfo(pdf).NumPages;
            [S2, A2, found] = slc.readPdfNarration(pdf, n);
            tc.verifyTrue(found);
            tc.verifyEqual(n, 5);                                   % \item<2-> で 1 枚増える
            tc.verifyEqual(sum(S2.text ~= ""), 5);
            tc.verifyEqual(sum(S2.textEn ~= ""), 5);
            tc.verifyEqual(height(A2), 2);                          % \pointhere{model} (overlay の 2 枚)
            copyfile(fullfile(root, "templates", "voicedslide-template-en.tex"), tc.Dir);
            pdf = slc.compileTex(fullfile(tc.Dir, "voicedslide-template-en.tex"));
            [S3, A3, found] = slc.readPdfNarration(pdf, pdfinfo(pdf).NumPages);
            tc.verifyTrue(found);
            tc.verifyEqual(sum(S3.textEn ~= ""), 5);
            tc.verifyEqual(height(A3), 2);
        end

        function texCompileAndEmbed(tc)
            % s2vnarration.sty で書いた tex を組版し、PDF の添付からセリフと位置を読む (TeX があるときだけ)
            [st, ~] = system("latexmk -v");
            tc.assumeEqual(st, 0, "latexmk がありません");
            root = fileparts(fileparts(mfilename("fullpath")));
            tex = fullfile(tc.Dir, "sample_narration.tex");
            src = readlines(fullfile(root, "samples", "tex", "sample_narration.tex"), Encoding="UTF-8");
            writelines(replace(src, "{このスライドでは", "{[!chime]このスライドでは"), tex, Encoding="UTF-8");   % 効果音の印もそのまま書ける (1.11.0)
            pdf = slc.compileTex(tex);
            [S, A, found] = slc.readPdfNarration(pdf, 3);
            tc.verifyTrue(found);
            tc.verifyEqual(S.text(1), "[!chime]このスライドでは[*画像復元]の考え方を説明します。");
            tc.verifyTrue(startsWith(S.text(2), "次に、[*@H]"));            % \narration<2> は 2 枚目
            tc.verifyTrue(endsWith(S.text(2), "これが逆問題です。"));        % \alert は外す
            tc.verifyTrue(contains(S.text(3), "50% の雑音"));
            tc.verifyEqual(S.textEn(1), "This slide explains the idea of [*image restoration|画像復元].");
            tc.verifyEqual(sort(A.name)', ["H", "H", "reg"]);
            [S2, A2, found2] = slc.readPdfNarration(pdf, 3, "no-such-pdfdetach");   % pdfdetach がなければ .s2v を読む
            tc.verifyTrue(found2); tc.verifyEqual(S2.text, S.text); tc.verifyEqual(height(A2), height(A));
            tc.verifyTrue(all(A.x > 0 & A.x < 1 & A.y > 0 & A.y < 1));
            P = slc.pdfWords(pdf);                              % beamer の箇条書きの記号 (▶) は「I」として出るので除く
            tc.verifyEqual(P(3).lines.text(end), "正則化");
            allWords = vertcat(P.words);
            tc.verifyFalse(any(allWords.text == "I"));
        end

        function cleanLlmOutput(tc)
            slide = "フィルタバンク 間引き処理 零値挿入処理 DCT";
            t = vs.cleanNarration("「*間引き処理*と[零値挿入処理]、DCT*を使う[*フィルタバンク]です。" + newline + ...
                "[*フィルタバンク]は便利です。[*存在しない語]もあります。", slide);
            tc.verifyEqual(t, "[*間引き処理]と[*零値挿入処理]、DCTを使う[*フィルタバンク]です。フィルタバンクは便利です。存在しない語もあります。");
            t = vs.cleanNarration("図を示します。この実験は VieWork/code/matlab/vie_sec10.m で作りました。以上です。", slide);
            tc.verifyEqual(t, "図を示します。以上です。");
            t = vs.cleanNarration("一文目です。" + join(repmat("長い文です", 1, 20), "") + "。三文目です。", slide, 30);
            tc.verifyEqual(t, "一文目です。");                      % 30 文字を超える前の文末で切る
            t = vs.cleanNarration("- 次に間引き処理[*間引き処理]を使います。", slide);   % qwen2.5 の出力の形
            tc.verifyEqual(t, "次に[*間引き処理]を使います。");
            t = vs.cleanNarration("We use the filter bank [*filter bank].", "filter bank", 300, "en");
            tc.verifyEqual(t, "We use the [*filter bank].");
        end

        function winrtMaleVoice(tc)
            % WinRT の日本語男性音声で合成でき、語ごとの時刻が音声の長さに収まる (Windows のみ)
            tc.assumeTrue(ispc, "Windows 専用");
            V = slc.listVoices("winrt");
            male = V.name(V.gender == "男性" & startsWith(V.language, "ja"));
            tc.assumeNotEmpty(male, "日本語の男性音声がありません");
            cfg = vs.defaultConfig();
            cfg.ttsEngine = "winrt"; cfg.voice = male(1);
            [y, w] = slc.synthesize("まず劣化モデルを確認します。", cfg);
            tc.verifyGreaterThan(numel(y) / cfg.sampleRate, 1);
            tc.verifyNotEmpty(w);
            tc.verifyTrue(issorted(w(:, 2)));
            tc.verifyLessThan(w(end, 2), numel(y) / cfg.sampleRate);
        end

        function projectRoundTrip(tc)
            cfg = vs.defaultConfig();
            cfg.fps = 25; cfg.voice = "テスト";
            f = fullfile(tc.Dir, "project.json");
            slc.saveProject(f, cfg);
            tc.verifyEqual(vs.loadProject(f), cfg);
            % JSON と同じフォルダの下のパスは相対で書かれ、読むと元に戻る (リポジトリに入れた設定を別の PC でも使えるように)
            cfg.dictFile = fullfile(tc.Dir, "words.csv"); cfg.outDir = fullfile(tc.Dir, "out");
            slc.saveProject(f, cfg);
            raw = jsondecode(fileread(f, Encoding="UTF-8"));
            tc.verifyEqual(string(raw.dictFile), "words.csv");
            tc.verifyEqual(string(raw.outDir), "out");
            tc.verifyEqual(vs.loadProject(f), cfg);
        end

        function settingsCoverConfig(tc)
            % 設定の項目はすべてアプリの画面から変えられる (project.json を手で書かせない)。
            % 画面に無くてよいのは、ファイルを選んで決まるものと、PC の設定で決まる uiLang だけ
            root = fileparts(fileparts(mfilename("fullpath")));
            src = readlines(fullfile(root, "VoicedSlideApp.m"), Encoding="UTF-8");
            i0 = find(contains(src, "function buildSettingsTab"), 1);
            i1 = i0 + find(strtrim(src(i0:end)) == "};", 1) - 1;
            inItems = regexp(src(i0:i1), '^\s*"(\w+)",', "tokens", "once");
            inItems = reshape(string(cellfun(@(c) c{1}, inItems(~cellfun(@isempty, inItems)), UniformOutput=false)), 1, []);
            elsewhere = ["pdfFile", "texFile", "pptxFile", "scriptFile", "outDir", "dictFile", "recordings", "refFile", "segmentFile", "uiLang"];
            names = string(fieldnames(vs.defaultConfig()))';
            missing = names(~ismember(names, [inItems, elsewhere]));
            tc.verifyEmpty(missing, "画面から変えられない設定: " + strjoin(missing, ", ") + " (設定タブの items に足す)");
        end

        function transcriptFormats(tc)
            % 文字起こし: Zoom の .vtt (話者名)・.srt・Whisper の json (openai-whisper と whisper.cpp)
            d = tc.Dir;
            writeText(fullfile(d, "z.vtt"), ["WEBVTT", "", "1", "00:00:01.000 --> 00:00:03.500", "講師: 今日は画像復元です。", "", ...
                "2", "00:00:04.000 --> 00:00:06.000", "学生A: 質問です", "", "3", "00:01:06.000 --> 00:01:08.250", "講師: えーと、終わります。"]);
            T = slc.readTranscript(fullfile(d, "z.vtt"));
            tc.verifyEqual(T.cues.start', [1 4 66]);
            tc.verifyEqual(T.cues.end(3), 68.25, AbsTol=1e-9);
            tc.verifyEqual(T.cues.speaker', ["講師", "学生A", "講師"]);
            tc.verifyEqual(T.cues.text(1), "今日は画像復元です。");
            writeText(fullfile(d, "s.srt"), ["1", "00:00:00,500 --> 00:00:02,000", "こんにちは", ""]);
            T = slc.readTranscript(fullfile(d, "s.srt"));
            tc.verifyEqual([T.cues.start, T.cues.end], [0.5 2]);
            tc.verifyEqual(T.cues.speaker, "");
            writeText(fullfile(d, "w.json"), '{"segments":[{"start":0.0,"end":2.0,"text":" えー 画像","words":[{"word":" えー","start":0.0,"end":0.6},{"word":" 画像","start":0.7,"end":1.9}]}]}');
            T = slc.readTranscript(fullfile(d, "w.json"));
            tc.verifyEqual(height(T.words), 2);
            [~, f] = vs.removeFillers(T.words.text);
            tc.verifyEqual(f', [true false]);
            writeText(fullfile(d, "c.json"), '{"transcription":[{"offsets":{"from":1000,"to":2500},"text":"画像","tokens":[{"text":"[_BEG_]","offsets":{"from":1000,"to":1000}},{"text":"画像","offsets":{"from":1000,"to":2500}}]}]}');
            T = slc.readTranscript(fullfile(d, "c.json"));
            tc.verifyEqual([T.cues.start, T.cues.end], [1 2.5]);
            tc.verifyEqual(T.words.text, "画像");                         % [_BEG_] は除く
        end

        function recordingPairs(tc)
            % 録音と文字起こしの組: Zoom の名前・json の優先・音声だけのファイルの優先・文字起こしのない録音
            d = fullfile(tc.Dir, "rec"); mkdir(d); mkdir(fullfile(d, "a")); mkdir(fullfile(d, "b"));
            f = @(p) fclose(fopen(fullfile(d, p), "w"));
            f("a/GMT20261001_Recording_1920x1080.mp4"); f("a/GMT20261001_Recording.m4a");
            f("a/GMT20261001_Recording.transcript.vtt"); f("a/GMT20261001_Recording.json");
            f("b/lecture.wav");
            [R, msgs] = vs.findRecordings(string(d));
            tc.verifyEqual(height(R), 1);
            tc.verifySubstring(R.media, "Recording.m4a");                 % 動画より音声だけのもの
            tc.verifySubstring(R.transcript, "Recording.json");           % 語ごとの時刻がある json
            tc.verifyTrue(any(contains(msgs, "lecture.wav")));            % 文字起こしがない
        end

        function afterRecordingTakes(tc)
            % アフレコ: 吹き込み (前後に無音) を保存し、無音を切ってクリックの時刻をずらし、ポインタにする
            cfg = vs.defaultConfig(); cfg.outDir = string(tc.Dir); cfg.voiceSource = "takes";
            cfg.takeFallback = "silent"; cfg.pointerMode = "semi"; cfg.padBefore = 0.5; cfg.padAfter = 0.5;
            fsRec = 44100;                                       % 録音は cfg.sampleRate と違ってよい
            t = (0:2 * fsRec - 1)' / fsRec;
            x = [zeros(fsRec, 1); 0.05 * sin(2 * pi * 220 * t); zeros(fsRec, 1)];   % 1 秒の無音 + 2 秒 + 1 秒
            vs.writeTake(cfg, 1, x, fsRec, [1.5 0.2 0.3; 0.5 0.9 0.9]);           % 2 回目は話し始めの前
            vs.writeTake(cfg, 1, x, fsRec, [1.5 0.2 0.3; 0.5 0.9 0.9]);           % やり直し → 前の分を _prev に
            f = vs.takeFile(cfg, 1);
            tc.verifyTrue(isfile(f.prevWav) && isfile(f.prevClicks));
            [y, clicks, found] = vs.takeAudio(cfg, 1);
            tc.verifyTrue(found);
            tc.verifyEqual(numel(y) / cfg.sampleRate, 2 + 0.15 + 0.25, AbsTol=0.05);    % 前後の無音を切る
            tc.verifyEqual(clicks(:, 1), [1.5 - 0.85; 0], AbsTol=0.03);              % 切った分ずらし、前は先頭に
            tc.verifyEqual(sqrt(mean(y(abs(y) > 0.02 * max(abs(y))).^2)), 0.1, RelTol=0.05);   % -20 dBFS
            [~, ~, found] = vs.takeAudio(cfg, 2);
            tc.verifyFalse(found);

            S = slc.emptyScript(2); S.text = ["[*観測モデル]を説明します。"; "まとめです。"];
            img = fullfile(tc.Dir, "s.png"); imwrite(zeros(36, 64, 3, "uint8"), img);
            clips = vs.buildClips(S, [img; img], cfg, slc.readDict(""), fullfile(tc.Dir, "audio"));
            tc.verifyEqual([clips(1).marks.kind], ["xy", "xy"]);                    % クリックが印の代わり
            tc.verifyEqual([clips(1).marks.t], 0.5 + [0.65 0], AbsTol=0.03);
            tc.verifyEqual([clips(1).marks.x], [0.2 0.9]);
            tc.verifyEmpty(clips(2).speech);                                          % 吹き込みなし → 無音
        end

        function organizeRecordingsSteps(tc)
            % 文の単位 → スライドへの割り当て → 区間の表 → 音声 (間・言いよどみの切り取り)
            d = tc.Dir;
            [st, ~] = system("ffmpeg -version");
            tc.assumeEqual(st, 0, "ffmpeg がありません");
            wav = fullfile(d, "lec.wav");
            fs = 48000; t = (0:1/fs:40-1/fs)';
            audiowrite(wav, 0.3 * sin(2*pi*220*t), fs);
            writeText(fullfile(d, "lec.vtt"), ["WEBVTT", "", ...
                "00:00:00.000 --> 00:00:08.000", "講師: ウェーブレット変換で多重解像度に分解します。", "", ...
                "00:00:08.000 --> 00:00:16.000", "講師: ウェーブレット変換の係数を量子化します。", "", ...
                "00:00:17.000 --> 00:00:19.000", "学生: 質問です。", "", ...
                "00:00:20.000 --> 00:00:30.000", "講師: 正則化で画像復元を安定にします。", "", ...
                "00:00:30.000 --> 00:00:40.000", "講師: 今日の天気は晴れです。"]);
            R = vs.findRecordings([string(wav), string(fullfile(d, "lec.vtt"))]);
            U = vs.transcriptUnits(R);
            tc.verifyEqual(height(U), 4);                                 % 学生の発言は除く
            slides = ["画像復元 正則化", "ウェーブレット変換 多重解像度 係数"];   % 順番を入れ替えた新しいスライド
            [G, info] = vs.arrangeSegments(U, R, slides);
            tc.verifyEqual(info.unit', [2 2 1 0]);                        % 天気の話は使わない
            tc.verifyEqual(G.slide', [1 2]);
            tc.verifyEqual([G.start(2), G.end(2)], [0 16]);               % 続いている 2 文は 1 区間に
            f = fullfile(d, "seg.csv");
            vs.writeSegments(f, G);
            G2 = vs.readSegments(f);
            tc.verifyEqual(G2.slide, G.slide);
            tc.verifyEqual(G2.end, G.end);
            cfg = vs.defaultConfig();
            [y, w, txt] = vs.recordingAudio(G2(G2.slide == 2, :), cfg, fullfile(d, "cache"));
            tc.verifyEqual(numel(y) / fs, 16, AbsTol=0.01);
            tc.verifyEqual(txt, G2.text(2));
            tc.verifyTrue(issorted(w(:, 1)) && w(end, 2) <= 16);
            G3 = G2; G3.slide(:) = 1;                                     % 離れた 2 区間: 間 0.35 秒が入る
            y3 = vs.recordingAudio(G3, cfg, fullfile(d, "cache"));
            tc.verifyEqual(numel(y3) / fs, 10 + 16 + 0.35, AbsTol=0.01);
            tc.verifyEqual(vs.segmentText(G2, 3), [G2.text(1); G2.text(2); ""]);
        end

        function recordingFallbackAndFill(tc)
            % 録音から整理: 区間のないスライドは元のセリフを残して音声合成で読み、「埋める」で別の録音から書き足す
            d = tc.Dir;
            [st, ~] = system("ffmpeg -version");
            tc.assumeEqual(st, 0, "ffmpeg がありません");
            fs = 48000; t = (0:1/fs:20-1/fs)';
            mkdir(fullfile(d, "a")); mkdir(fullfile(d, "b"));
            audiowrite(fullfile(d, "a", "lec.wav"), 0.3 * sin(2*pi*220*t), fs);
            writeText(fullfile(d, "a", "lec.vtt"), ["WEBVTT", "", "00:00:00.000 --> 00:00:10.000", "ウェーブレット変換で多重解像度に分解します。"]);
            audiowrite(fullfile(d, "b", "lec2.wav"), 0.3 * sin(2*pi*220*t), fs);
            writeText(fullfile(d, "b", "lec2.vtt"), ["WEBVTT", "", "00:00:00.000 --> 00:00:10.000", "正則化で画像復元を安定にします。"]);
            % スライドの文字 (PDF の代わりに、pointerContext と同じ形の ctx を作る)
            line = @(txt) table(txt, 0.1, 0.4, 0.9, 0.5, 0.1, VariableNames=["text", "x0", "y0", "x1", "y1", "height"]);
            ctx = struct(pages=struct(lines={line("ウェーブレット変換 多重解像度"); line("画像復元 正則化")}), ...
                useOcr=false, imgs=strings(2, 1));
            ctx.boiler = {false; false};
            cfg = vs.defaultConfig(); cfg.recordings = string(fullfile(d, "a")); cfg.outDir = string(d);
            S = slc.emptyScript(2); S.text = ["元のセリフ1"; "元のセリフ2"];
            f = fullfile(d, "seg.csv");
            [S1, G1] = vs.organizeRecordings(cfg, ctx, S, f);
            tc.verifyEqual(unique(G1.slide)', 1);
            tc.verifyNotEqual(S1.text(1), "元のセリフ1");                      % 区間の文
            tc.verifyEqual(S1.text(2), "元のセリフ2");                         % 区間のないスライドは元のまま
            cfg.recordings = string(fullfile(d, "b"));
            [S2, G2, msgs] = vs.organizeRecordings(cfg, ctx, S1, f, "fill");
            tc.verifyEqual(sort(unique(G2.slide))', [1 2]);
            tc.verifyEqual(G2(G2.slide == 1, :), G1);                          % 今の表は残る
            tc.verifyTrue(any(contains(msgs, "書き足しました")));
            tc.verifyNotEqual(S2.text(2), "元のセリフ2");
            tc.verifyError(@() vs.organizeRecordings(cfg, ctx, S2, f, "fill"), ?MException);   % もう空きがない
            % 区間のないスライドを音声合成で読む (ここでは外部コマンドで 1 秒の音を作る) と、合成音声の印の対象になる
            vs.writeSegments(f, G1);
            cfg.voiceSource = "recording"; cfg.segmentFile = string(f); cfg.recFallback = "tts";
            cfg.ttsEngine = "command"; cfg.ttsCommand = 'ffmpeg -y -loglevel error -f lavfi -i sine=frequency=440:duration=1 -metadata comment="{in}" "{out}"';
            img = fullfile(d, "s.png"); imwrite(255 * ones(36, 64, 3, "uint8"), img);
            clips = vs.buildClips(S1, [img; img], cfg, slc.readDict(""), fullfile(d, "audio"));
            tc.verifyEqual([clips.synth], [false true]);
            tc.verifyEqual(diff(clips(2).speech), 1, AbsTol=0.05);
            cfg.recFallback = "silent";
            clips = vs.buildClips(S1, [img; img], cfg, slc.readDict(""), fullfile(d, "audio"));
            tc.verifyEqual([clips.synth], [false false]); tc.verifyEmpty(clips(2).speech);
        end

        function videoSlidesOcr(tc)
            % 録画 (画面共有) の場面ごとに OCR して、映っていたスライドを求める (右側に参加者の映像の帯がある配置)
            [st, ~] = system("ffmpeg -version");
            tc.assumeEqual(st, 0, "ffmpeg がありません");
            tc.assumeTrue(exist("ocr", "file") > 0 && exist("insertText", "file") > 0, "Computer Vision Toolbox がありません");
            d = tc.Dir;
            words = ["ウェーブレット変換", "画像復元 正則化"];
            f = string(listTrueTypeFonts);
            font = f(find(startsWith(f, ["Yu Gothic", "Meiryo", "MS Gothic", "Noto Sans CJK JP", "IPAGothic", "fonts-japanese-gothic"]), 1));
            tc.assumeNotEmpty(font, "日本語の書体がありません");
            for k = 1:2                                  % 共有画面 (白地に黒い大きな文字) + 右に暗い帯 (参加者の映像)
                frame = [255 * ones(400, 534, 3, "uint8"), 30 * ones(400, 250, 3, "uint8")];
                frame = insertText(frame, [40 160], words(k), Font=char(font), FontSize=40, BoxOpacity=0, TextColor="black");
                imwrite(frame, fullfile(d, sprintf("f%d.png", k)));
            end
            video = fullfile(d, "lecture.mp4");
            system(sprintf('ffmpeg -v error -y -loop 1 -t 10 -i "%s" -loop 1 -t 10 -i "%s" -filter_complex "[0][1]concat=n=2:v=1,format=yuv420p" -r 5 "%s"', ...
                fullfile(d, "f1.png"), fullfile(d, "f2.png"), video));
            line = @(txt) table(txt, 0.1, 0.4, 0.9, 0.5, 0.1, VariableNames=["text", "x0", "y0", "x1", "y1", "height"]);
            ctx = struct(pages=struct(lines={line("ウェーブレット変換 多重解像度"); line("画像復元 正則化")}), useOcr=false, imgs=strings(2, 1));
            ctx.boiler = {false; false};
            cfg = vs.defaultConfig(); cfg.recVideoMinScore = 0.5;
            scenes = vs.videoSlides(string(video), ctx, cfg, fullfile(d, "cache"));
            tc.verifyGreaterThanOrEqual(height(scenes), 2);
            mid = (scenes.start + scenes.end) / 2;
            tc.verifyEqual(scenes.slide(mid < 10)', ones(1, nnz(mid < 10)));
            tc.verifyEqual(scenes.slide(mid > 10)', 2 * ones(1, nnz(mid > 10)));
        end

        function uiLanguage(tc)
            % 画面の言語 (2026-10-17): 英語の表、包んだ文がすべて表にあるか、%d・%s の数と順が同じか
            slc.uiLang("en");
            tc.verifyEqual(vs.tr("PDF を選んでください。"), "Choose a PDF. ");
            tc.verifyEqual(vs.tr("表にない文"), "表にない文");                     % 表にない文は日本語のまま
            tc.verifyEqual(vs.tr(["日本語", "英語"]), ["Japanese", "English"]);
            tc.verifyEqual(string(sprintf(vs.tr("スライド %d / %d"), 3, 30)), "Slide 3 / 30");
            tc.verifyTrue(startsWith(vs.tr("🔒 録音・文字起こし・学習した声は PC の外に出しません (LLM は Ollama のときだけ使います)"), "🔒 Recordings"));
            slc.uiLang("ja");
            tc.verifyEqual(vs.tr("PDF を選んでください。"), "PDF を選んでください。");
            root = fileparts(fileparts(mfilename("fullpath")));
            L = readlines(fullfile(root, "resources", "i18n_en.csv"), Encoding="UTF-8");
            t = regexp(L(2:end), '^"((?:[^"]|"")*)","((?:[^"]|"")*)"$', "tokens", "once");
            t = t(~cellfun(@isempty, t));
            ja = cellfun(@(x) replace(string(x{1}), '""', '"'), t); en = cellfun(@(x) replace(string(x{2}), '""', '"'), t);
            spec = @(s) string(regexp(s, '%[-+ 0#]*\d*(?:\.\d+)?[dsfgx%]', "match"));
            for i = 1:numel(ja)
                tc.verifyEqual(spec(en(i)), spec(ja(i)), "書式が違う: " + ja(i));
            end
            files = [fullfile(root, "VoicedSlideApp.m"); string({dir(fullfile(root, "+vs", "*.m")).folder}') + filesep + string({dir(fullfile(root, "+vs", "*.m")).name}')];
            missing = strings(0, 1);
            for f = files'
                c = readlines(f, Encoding="UTF-8");            % fileread は 🔒 などの 4 バイトの文字を壊す
                c = join(c(~startsWith(strtrim(c), "%")), newline);   % 注釈の例は除く
                k = regexp(c, '(?<![\w.])(?:vs\.)?tr\("((?:[^"\n]|"")*)"\)', "tokens");
                for j = 1:numel(k)
                    key = replace(string(k{j}{1}), '""', '"');
                    if ~ismember(key, ja), missing(end+1, 1) = key; end %#ok<AGROW>
                end
            end
            tc.verifyEmpty(unique(missing), "英訳のない文 (resources/i18n_en.csv に足す)");
        end

        function micTestVerdict(tc)
            % マイクのテスト: 雑音・声の大きさ・音割れ・声が拾えないの判定 (作った信号で)
            fs = 48000; rng(1);
            t = (0:8 * fs - 1)' / fs;
            env = double(mod(t, 1) < 0.6);                                   % 0.6 秒話して 0.4 秒休む
            noise = 10^(-70/20) * randn(3 * fs, 1);
            good = 10^(-20/20) * randn(size(t)) .* env + 10^(-70/20) * randn(size(t));   % 帯域の広い「声」
            r = vs.micCheck(noise, good, fs);
            tc.verifyTrue(r.ok); tc.verifyEqual(r.voiceDb, -20, AbsTol=1); tc.verifyEqual(r.noiseDb, -70, AbsTol=1);
            tc.verifyTrue(all(startsWith(r.lines, "◎")));
            tc.verifyEqual(r.headline, "◎ このマイクで録音できます");
            r = vs.micCheck(noise, min(max(10 * good, -1), 1), fs);              % 音割れ
            tc.verifyFalse(r.ok); tc.verifyTrue(r.clipped);
            tc.verifyTrue(any(contains(r.lines, "音割れ")));
            r = vs.micCheck(10^(-40/20) * randn(3 * fs, 1), good, fs);          % 部屋がうるさい
            tc.verifyFalse(r.ok); tc.verifyTrue(startsWith(r.lines(1), "×"));
            tc.verifyTrue(contains(r.headline, "雑音"));                          % いちばん効く問題と直し方・次のボタン
            tc.verifyTrue(contains(r.fix, "止める") && contains(r.fix, "もう一度テストする"));
            bad = r.lines(~startsWith(r.lines, "◎"));                           % × / ○ の行には直し方がある
            tc.verifyTrue(all(contains(bad, "。") & strlength(bad) > 40));
            r = vs.micCheck(noise, good(1:2 * fs), fs);                         % 読んだ所が短すぎる (1.2 秒)
            tc.verifyFalse(r.ok); tc.verifyTrue(any(contains(r.lines, "短すぎます")));
            r = vs.micCheck(noise, noise(1:fs), fs);                            % 声が拾えない
            tc.verifyFalse(r.ok); tc.verifyTrue(any(contains(r.lines, "声が拾えていません")));
            hum = 10^(-55/20) * sin(2 * pi * 50 * (0:3 * fs - 1)' / fs);         % 電源のハム
            r = vs.micCheck(noise + hum, good + 10^(-55/20) * sin(2 * pi * 50 * t), fs);
            tc.verifyTrue(any(contains(r.lines, "ハム")));
            tc.verifyTrue(any(startsWith(vs.micCheck(noise, good, fs).lines, "◎ 声の高い音")));
            bt = resample(resample(good, 1, 3), 3, 1) + 10^(-70/20) * randn(size(t));   % 16 kHz で録った声 (Bluetooth)
            r = vs.micCheck(noise, bt, fs);
            tc.verifyFalse(r.ok); tc.verifyTrue(any(startsWith(r.lines, "× 声の高い音")));
            % 雑音を消すマイク (黙っている間が -100 dBFS。Bluetooth のヘッドセット G9)
            quiet = @(n) 10^(-100/20) * randn(n, 1);
            r = vs.micCheck(quiet(3 * fs), 10^(-10/20) * good .* env + quiet(numel(good)), fs);   % 間も消す。声 -30 dBFS は ◎
            tc.verifyTrue(r.suppressed); tc.verifyTrue(r.ok);
            tc.verifyTrue(startsWith(r.headline, "○ 録音できます") && contains(r.headline, "ノイズ抑制"));
            tc.verifyTrue(any(startsWith(r.lines, "◎ 声の大きさ")));
            tc.verifyTrue(any(startsWith(r.lines, "－ 声と雑音の差")));
            tc.verifyTrue(any(startsWith(r.lines, "◎ 声の高い音")));
            bq = lowpass(good, 7500, fs, Steepness=0.95, StopbandAttenuation=80) + quiet(numel(good));   % 16 kHz で録った声 (8 kHz より上がない)      % 雑音を消しても、16 kHz の声は声どうしの比で × にする
            r = vs.micCheck(quiet(3 * fs), bq, fs);
            tc.verifyFalse(r.ok); tc.verifyTrue(any(startsWith(r.lines, "× 声の高い音")));
            tc.verifyEqual(vs.micCheck(noise, good, fs).pops, 0);
            pop = good; i0 = 2 * fs;                                            % 息の吹かれ (40 Hz の強い一瞬)
            pop(i0 + (1:round(0.04 * fs))) = pop(i0 + (1:round(0.04 * fs))) + 0.6 * sin(2 * pi * 40 * (1:round(0.04 * fs))' / fs);
            r = vs.micCheck(noise, pop, fs);
            tc.verifyEqual(r.pops, 1); tc.verifyTrue(any(contains(r.lines, "吹かれ")));
            % 雑音が大きい (声との差 20 dB) ときに、全部読んでも「短すぎます」と出ていた
            cc = vs.defaultConfig(); cc.ttsEngine = "command"; cc.ttsCommand = slc.findTtsCommand();
            if ispc, cc.ttsEngine = "windows"; end                              % 本物の話し声 (無音の間や子音を含む)
            sp = [];
            if ispc || cc.ttsCommand ~= ""
                sp = slc.synthesize("さっそく、写真の失敗を修正してみましょう。パソコンのファイルを開き、ボタンを三回押します。うまくいきましたか？", cc, 1);
            end
            if ~isempty(sp)
                sp = resample(sp, 48000, vs.defaultConfig().sampleRate);
                sp = sp / sqrt(mean(sp(abs(sp) > 0.02 * max(abs(sp))).^2)) * 10^(-28/20);   % 声 -28 dBFS
                nz = @(n) 10^(-48/20) * randn(n, 1);                                       % 雑音 -48 dBFS
                r = vs.micCheck(nz(3 * fs), [nz(fs); sp + nz(numel(sp)); nz(fs)], fs);
                tc.verifyFalse(any(contains(r.lines, "短すぎます")), "全部読んだのに短すぎますと出た");
                tc.verifyGreaterThan(r.voiceSec, 4);
                tc.verifyTrue(contains(r.headline, "雑音"));
            end
            r = vs.micCheck(zeros(3 * fs, 1), zeros(8 * fs, 1), fs);             % 入力がまったく無い
            tc.verifyFalse(r.ok); tc.verifyTrue(contains(r.lines(1), "入力が無音"));
            v = vs.micVolume("");                                              % 入力の音量を読む (変えない。OS の設定なので)
            tc.verifyTrue(all(isfield(v, ["ok", "why", "scalar", "db", "maxDb", "room", "name"])));
            if v.ok, tc.verifyTrue(v.scalar >= 0 && v.scalar <= 1.5); else, tc.verifyTrue(strlength(v.why) > 0); end
            if ispc && v.ok && isfinite(v.db)                                 % Windows: -3 dB 変えて戻す (必ず元の音量に戻す)
                c = onCleanup(@() vs.micVolume("", Scalar=v.scalar));
                w = vs.micVolume("", ChangeDb=-3);
                tc.verifyTrue(w.ok, w.why); tc.verifyEqual(w.db, max(v.db - 3, -Inf), AbsTol=0.6);
                clear c
                tc.verifyEqual(vs.micVolume("").scalar, v.scalar, AbsTol=0.02);
            end
            [names, ids] = slc.micDevices();                                    % 先頭はシステムの既定
            tc.verifyEqual(ids(1), -1); tc.verifyEqual(numel(names), numel(ids));
        end

        function builtinTrainSentences(tc)
            % 学習用の声の組み込みの文 (資料が無くても録れる)
            T = vs.builtinSentences("ja");
            tc.verifyEqual(height(T), 100);
            tc.verifyEqual(numel(unique(T.text)), 100);
            tc.verifyTrue(all(T.slide == 0));
            tc.verifyTrue(all(endsWith(T.text, ["。", "？"])), "文は 。か ？で終わる");
            tc.verifyGreaterThan(mean(endsWith(T.text, ["す。", "ます。", "です。", "？", "う。", "ね。"])), 0.6, "文の終わりの形 (です・ます・疑問文) が多い");
            tc.verifyFalse(any(contains(T.text, regexpPattern("[A-Za-z]"))), "英字を入れない");
            tc.verifyEqual(height(vs.builtinSentences("xx")), 0);
            cfg = vs.defaultConfig();
            tc.verifyEqual(cfg.trainText, "auto");
        end

        function trainJobStatus(tc)
            % アプリから声を学習する: 進み具合をログの数字から読む・終わり・失敗・止めた
            root = fullfile(tc.Dir, "sbv2"); mkdir(fullfile(root, "Data", "t1"));
            job = struct(name="t1", root=root, out=fullfile(tc.Dir, "t1.out"), done=fullfile(tc.Dir, "t1.done"), pid="", started=datetime("now"), epochs=100);
            tc.verifyEqual(vs.trainStatus(job).state, "prep");
            writelines(["100%|##########| 50/50 [00:03<00:00]", ...
                "Epoch 3(50%)/100:   2%|2         | 40/1300 [00:12<06:20,  3.20it/s]", ...
                "Epoch 4(10%)/100:   3%|3         | 41/1300 [00:13<06:19,  3.21it/s]"], fullfile(root, "Data", "t1", "train_s2v.log"));
            s = vs.trainStatus(job);
            tc.verifyEqual([s.state, s.eta], ["train", "06:19"]);
            tc.verifyEqual([s.step, s.total], [41, 1300]);
            m = fullfile(tc.Dir, "t1.safetensors"); writelines("x", m);
            writelines(["学習の声: 50 個", "SBV2_MODEL " + m], job.out); writelines("0", job.done);
            s = vs.trainStatus(job);
            tc.verifyEqual(s.state, "done"); tc.verifyEqual(s.model, string(m));
            writelines(["学習の声: 50 個", "失敗: train_ms_jp_extra.py (ログ: x)"], job.out); writelines("1", job.done);
            s = vs.trainStatus(job);
            tc.verifyEqual(s.state, "failed"); tc.verifyTrue(startsWith(s.message, "失敗:"));
            writelines("stopped", job.done);
            tc.verifyEqual(vs.trainStatus(job).state, "stopped");
            tc.verifyError(@() vs.trainStart("x.list", "日本語", 100, vs.defaultConfig()), "vs:trainName");
        end

        function trainClearAll(tc)
            % 録った声をすべて消す。ほかのファイルには触れない
            d = fullfile(tc.Dir, "voice"); mkdir(d);
            x = 0.1 * sin(2 * pi * 200 * (0:4799)' / 48000);
            vs.trainSave(d, 1, x, 48000, "一つ目の文です。");
            vs.trainSave(d, 2, x, 48000, "二つ目の文です。");
            writelines("メモ", fullfile(d, "memo.txt"));
            n = vs.trainClear(d);
            tc.verifyEqual(n, 2);
            tc.verifyEmpty(dir(fullfile(d, "0*.*")));
            tc.verifyTrue(isfile(fullfile(d, "memo.txt")), "利用者のファイルは残す");
            tc.verifyEqual(strtrim(join(readlines(fullfile(d, "samples.list")), "")), "", "一覧は空");
            tc.verifyEqual(vs.trainClear(fullfile(tc.Dir, "none")), 0);
        end

        function trainVoiceData(tc)
            % 学習用の読み上げ: 文の分け方・保存先 (同期フォルダの見分け)・確かめ (話し終えた後の間)・保存と一覧
            S = slc.emptyScript(2);
            S.text(1) = "このスライドでは、[*画像復元]について説明します。では、どうでしょうか？短い。";
            S.text(2) = "次に[*0.5,0.5]右の図を見てください。このスライドでは、[*画像復元]について説明します。";
            T = vs.trainSentences(S, "ja");
            tc.verifyEqual(T.text, ["このスライドでは、画像復元について説明します。"; "では、どうでしょうか？"; "次に右の図を見てください。"]);
            tc.verifyEqual(T.slide, [1; 1; 2]);
            % 録る順: 録ってある文が先、次にです・ます終わり・英字のない文、残りは元の順
            txt = ["Zoom の VTT を読み込む。"; "これは画像です。"; "長い文"+join(repmat("あいうえおかきくけこ", 1, 5), ""); "音声を作ります。"; "これは画像です。また"];
            o = vs.trainOrder(txt, [false; false; false; false; true], 3);
            tc.verifyEqual(o(1), 5); tc.verifyEqual(sort(o), 1:5);
            tc.verifyEqual(o(2), 4);                                             % 似た文 (2) と英字の文 (1) は後ろに
            tc.verifyGreaterThan(find(o == 1), find(o == 4));
            [d, synced] = vs.trainVoiceDir("t", fullfile(tc.Dir, "local")); tc.verifyFalse(synced); tc.verifyTrue(isfolder(d));
            [~, synced] = vs.trainVoiceDir("t", fullfile(tc.Dir, "OneDrive", "x")); tc.verifyTrue(synced);
            fs = 48000; rng(2); t = (0:2 * fs - 1)' / fs;
            v = 0.1 * randn(size(t)) .* (mod(t, 0.5) < 0.35) + 1e-4 * randn(size(t));   % 2 秒の「声」 (間にも雑音 -80 dBFS)
            cfg = vs.defaultConfig(); cfg.whisperCpp = "none"; cfg.whisperModel = "";
            ok = vs.trainCheck([1e-4 * randn(0.3 * fs, 1); v; 1e-4 * randn(0.6 * fs, 1)], fs, "テスト", cfg);
            cut = vs.trainCheck([1e-4 * randn(0.3 * fs, 1); v(1:end - 0.2 * fs); 0.1 * randn(0.1 * fs, 1)], fs, "テスト", cfg);
            tc.verifyGreaterThan(ok.tail, 0.4); tc.verifyFalse(cut.ok);
            tc.verifyTrue(any(contains(cut.lines, "話し終えた後の間")));
            tc.verifyFalse(any(contains(ok.lines, ["雑音", "ノイズ抑制"]))); tc.verifyEqual(ok.noiseDb, -80, AbsTol=2);   % 書き起こしは雑音の「声」なので見ない
            % 1 文ごとの雑音: 声との差 20 dB は ×、雑音を消すマイク (-100 dBFS) は ○ で知らせる
            nz = @(n, d) 10^(d/20) * randn(n, 1);
            noisy = vs.trainCheck([nz(0.3 * fs, -45); v + nz(numel(v), -45); nz(0.6 * fs, -45)], fs, "テスト", cfg);
            tc.verifyFalse(noisy.ok); tc.verifyTrue(any(startsWith(noisy.lines, "× 雑音が大きすぎます")));
            tc.verifyGreaterThan(noisy.tail, 0.4);                                % 雑音が大きくても、終わりの間を測れる
            sup = vs.trainCheck([nz(0.3 * fs, -100); 0.1 * randn(size(t)) .* (mod(t, 0.5) < 0.35) + nz(numel(v), -100); nz(0.6 * fs, -100)], fs, "テスト", cfg);
            tc.verifyTrue(sup.suppressed); tc.verifyTrue(any(startsWith(sup.lines, "○") & contains(sup.lines, "ノイズ抑制")));
            [list, minutes] = vs.trainSave(d, 3, v, fs, "読みの文");
            tc.verifyEqual(minutes, 2 / 60, AbsTol=1e-3);
            L = readlines(list, Encoding="UTF-8"); L = L(strlength(L) > 0);
            tc.verifyEqual(numel(L), 1); tc.verifyTrue(endsWith(L, "|lecturer|ja|読みの文") && contains(L, "0003.wav"));
            z = fullfile(tc.Dir, "usb", "voice.zip"); mkdir(fileparts(z));      % 別の PC へ: 書き出して取り込む
            tc.verifyEqual(vs.trainExport(d, z), 1);
            tc.verifyError(@() vs.trainExport(d, fullfile(tc.Dir, "OneDrive", "v.zip")), "vs:synced");
            tc.verifyTrue(all(arrayfun(@vs.isSyncedPath, ["G:\マイドライブ\v.zip", "G:\共有ドライブ\v.zip", ...
                "C:\Users\me\OneDrive - Example\デスクトップ\v.zip", "/Users/me/Library/Mobile Documents/iCloud/v.zip"])));
            tc.verifyFalse(vs.isSyncedPath("E:\voice_train.zip"));
            [d2, n] = vs.trainImport(z, "imported");
            c = onCleanup(@() rmdir(d2, "s"));
            tc.verifyEqual(n, 1); tc.verifyTrue(isfile(fullfile(d2, "0003.wav")));
            L2 = readlines(fullfile(d2, "samples.list"), Encoding="UTF-8");
            tc.verifyTrue(startsWith(L2(1), "0003.wav|"));                       % 一覧からの相対のまま
            % 合言葉で暗号化して運ぶ (1.8.0。アプリの［書き出す (暗号化)…］はいつもこれ)
            e = fullfile(tc.Dir, "usb", "voice.s2vtrain");
            tc.verifyEqual(vs.trainExport(d, e, Passphrase="合言葉"), 1);
            tc.verifyTrue(vs.trainImport(e)); tc.verifyFalse(vs.trainImport(z));   % 暗号化してあるか
            tc.verifyFalse(isfile(fullfile(d, ".export.zip")), "暗号化する前の zip は残さない");
            tc.verifyError(@() vs.trainImport(e, "imported2"), "vs:trainPass");
            d3 = vs.trainVoiceDir("imported2"); c3 = onCleanup(@() rmdir(d3, "s"));
            tc.verifyError(@() vs.trainImport(e, "imported2", Passphrase="ちがう"), "slc:cryptAuth");
            [d3, n3, got] = vs.trainImport(e, "imported2", Passphrase="合言葉");
            tc.verifyEqual(n3, 1); tc.verifyTrue(isfile(fullfile(d3, "0003.wav")));
            tc.verifyEqual(got, "0003.wav", "取り込んだ声の名前 (窓が数を出す)");
            tc.verifyFalse(isfile(fullfile(d3, ".import.zip")), "開いた zip は残さない");
        end

        function sbv2Engine(tc)
            % 日本語向けの音声合成 (Style-Bert-VITS2): モデルがない・見つからないときは分かるエラー。印の名前
            cfg = vs.defaultConfig(); cfg.ttsEngine = "sbv2"; cfg.sbv2Model = fullfile(tc.Dir, "none.safetensors");
            [root, ~] = slc.findSbv2(cfg);
            if root ~= ""
                tc.verifyError(@() slc.synthesize("テスト", cfg), "slc:sbv2");
            end
            cfg.sbv2Root = fullfile(tc.Dir, "nowhere");
            [~, ~, script] = slc.findSbv2(cfg);
            tc.verifyTrue(isfile(script));                                     % tools/sbv2_tts.py
            tc.verifyEqual(vs.ttsModelName(cfg), "Style-Bert-VITS2 JP-Extra");
        end

        function sovitsEngine(tc)
            % 講義の声に似せる (GPT-SoVITS): 参照音声がなければ分かるエラー。キャッシュの条件に参照音声・版・抑揚を入れる
            cfg = vs.defaultConfig(); cfg.ttsEngine = "sovits"; cfg.sovitsRef = fullfile(tc.Dir, "none.wav");
            [root, ~] = slc.findSovits(cfg);
            if root ~= ""
                tc.verifyError(@() slc.synthesize("テスト", cfg), "slc:sovits");
            end
            cfg.sovitsRoot = fullfile(tc.Dir, "nowhere"); cfg.sovitsRef = "";
            [~, ~, script] = slc.findSovits(cfg);
            tc.verifyTrue(isfile(script));                                     % tools/sovits_tts.py
            if root == ""
                tc.verifyError(@() slc.synthesize("テスト", cfg), "slc:sovits");   % 見つからなければ分かるエラー
            end
        end

        function rewriteFromLecture(tc)
            % 講義の内容から書き直す: スライドごとに講師が話した文を集める (録画がなければ言葉で)。OpenAI には送らない
            d = tc.Dir; fs = 48000; t = (0:1/fs:20-1/fs)';
            audiowrite(fullfile(d, "lec.wav"), 0.3 * sin(2*pi*220*t), fs);
            writeText(fullfile(d, "lec.vtt"), ["WEBVTT", "", "00:00:00.000 --> 00:00:05.000", "ウェーブレット変換で多重解像度に分解します。", "", ...
                "00:00:05.000 --> 00:00:10.000", "正則化で画像復元を安定にします。"]);
            line = @(txt) table(txt, 0.1, 0.4, 0.9, 0.5, 0.1, VariableNames=["text", "x0", "y0", "x1", "y1", "height"]);
            ctx = struct(pages=struct(lines={line("ウェーブレット変換 多重解像度"); line("画像復元 正則化")}), useOcr=false, imgs=strings(2, 1));
            ctx.boiler = {false; false};
            cfg = vs.defaultConfig(); cfg.recordings = string(d); cfg.outDir = string(d);
            [refs, ~, sec] = vs.lectureBySlide(cfg, ctx, slc.emptyScript(2));
            tc.verifyTrue(contains(refs(1), "多重解像度") && contains(refs(2), "正則化"));
            tc.verifyGreaterThan(sec, [0; 0]);
            cfg.llmProvider = "openai";
            tc.verifyError(@() vs.generateScript(slc.emptyScript(2), ctx, cfg, "rewrite", 1:2, [], "ja", refs), "vs:rewrite");
        end

        function synthBadgeDrawn(tc)
            % 合成音声の印: 右上に濃い灰色の下地で描く (Computer Vision Toolbox があるとき)
            tc.verifyEqual(vs.defaultConfig().synthBadge, "all");              % 既定は「いつも」
            tc.assumeTrue(exist("insertText", "file") > 0, "insertText がありません");
            img = 255 * ones(360, 640, 3, "uint8");
            out = vs.synthBadge(img, vs.defaultConfig());
            corner = out(1:40, 400:end, :);
            dark = all(corner < 120, 3);
            tc.verifyGreaterThan(nnz(dark), 200);
            tc.verifyEqual(out(200:end, :, :), img(200:end, :, :));             % ほかの所は変えない
            % 4:3 のスライドを 16:9 にしたとき (1.11.3): 印は右の黒帯の中だけに描き、スライドの部分は変えない
            src = 255 * ones(768, 1024, 3, "uint8");
            frame = slc.fitImage(src, 1920, 1080);
            c = vs.defaultConfig();
            c.synthBadgeText = "合成音声: Open JTalk (pyopenjtalk) / HTS Voice「NIT ATR503 M001」© 名古屋工業大学 (CC BY 3.0)";
            out = vs.synthBadge(frame, c, size(src));
            % 画像化した絵がすでに黒帯込みの 16:9 のとき (slc.pdfToImages): writeVideo はスライドの範囲 cb の縦横比を渡す
            boxed = slc.fitImage(src, 1920, 1080); cb = slc.contentBox(1024, 768, 1920, 1080);
            out2 = vs.synthBadge(boxed, c, cb([4 3]));
            [~, cc] = find(any(out2 ~= boxed, 3));
            tc.verifyGreaterThanOrEqual(min(cc), cb(1) + cb(3), "黒帯込みの絵でも、印は右の帯の中 (スライドに重ねない)");
            tc.verifyEqual(out(:, 1:1680, :), frame(:, 1:1680, :));             % 帯は 1680 列目から右
            tc.verifyGreaterThan(nnz(any(out(:, 1681:end, :) ~= 0, 3)), 2000);  % 帯の中に描いた
            c = vs.defaultConfig(); c.ttsEngine = "sovits";                     % 印に載せるモデルの名前
            tc.verifyEqual(vs.ttsModelName(c), "GPT-SoVITS v2ProPlus");
            c.ttsEngine = "command"; c.ttsCommand = 'open_jtalk -x dic -m v.htsvoice -ow "{out}" "{in}"';
            tc.verifyEqual(vs.ttsModelName(c), "Open JTalk");
            c.ttsEngine = "winrt"; c.voice = "Microsoft Ichiro";
            tc.verifyEqual(vs.ttsModelName(c), "Microsoft Ichiro");
        end

        function popplerPreferred(tc)
            % PATH の先頭に Xpdf 版の pdftotext (Git for Windows 付属) があっても、Poppler 版を選ぶ
            xpdf = "C:\Program Files\Git\mingw64\bin\pdftotext.exe";
            tc.assumeTrue(isfile(xpdf), "Git の Xpdf 版 pdftotext がありません");
            old = getenv("PATH");
            c = onCleanup(@() setenv("PATH", old));
            setenv("PATH", fileparts(xpdf) + pathsep + old);
            exe = slc.popplerTool(vs.defaultConfig(), "pdftotext");
            [~, h] = system(sprintf('"%s" -h', exe));
            tc.verifySubstring(string(h), "-bbox-layout");
        end

        function docVersion(tc)
            % ドキュメントに書いたバージョンがアプリ (vs.version) と同じか
            root = fileparts(fileparts(mfilename("fullpath")));
            v = regexp(vs.version(), '^(\S+) \((\S+)\)$', 'tokens', 'once');
            want = v(1) + "（" + v(2) + "）";
            for f = ["README.md", "MANUAL.md", "CHANGELOG.md", fullfile("docs", "tutorial", "voicedslide-tutorial.tex"), fullfile("docs", "manual", "voicedslide-manual.tex")]
                if startsWith(f, "docs") && ~isfile(fullfile(root, f)), continue; end   % MATLAB Drive の写しには tex が無い
                tc.verifySubstring(string(fileread(fullfile(root, f), Encoding="UTF-8")), want, f);
            end
        end

        function externalAiRoundTrip(tc)
            % 外部の生成 AI: 返事の取り込み (前後の会話・コードブロックの囲みを除き、書かれたスライドだけ上書き)
            S = slc.emptyScript(3);
            S.text(1) = "元のセリフ";
            reply = join(["了解しました。", "```markdown", "# slide 2", "[*画像復元]の考え方です。", "", ...
                "# slide 3", "まとめです。", "```", "ほかに何かありますか？"], newline);
            [S2, k] = vs.importNarration(S, reply, "ja");
            tc.verifyEqual(k, [2 3]);
            tc.verifyEqual(S2.text, ["元のセリフ"; "[*画像復元]の考え方です。"; "まとめです。"]);
            [S3, k] = vs.importNarration(S, "# slide 1" + newline + "Hello.", "en");   % @en の付け忘れ
            tc.verifyEqual(k, 1);
            tc.verifyEqual(S3.textEn(1), "Hello.");
            tc.verifyEqual(S3.text(1), "元のセリフ");
            tc.verifyError(@() vs.importNarration(S, "見出しなし", "ja"), ?MException);
            [rules, refRule] = vs.narrationRules("ja");                         % 依頼文と LLM で共通の条件
            tc.verifyTrue(all(startsWith(rules, "- ")) && ~isempty(refRule));
        end

        function commandEngine(tc)
            % 外部コマンドの音声合成 ({in} → {out} の WAV)。ここでは ffmpeg で 1 秒の音を作らせる
            [st, ~] = system("ffmpeg -version");
            tc.assumeEqual(st, 0, "ffmpeg がありません");
            cfg = vs.defaultConfig(); cfg.ttsEngine = "command";
            cfg.ttsCommand = 'ffmpeg -y -loglevel error -f lavfi -i sine=frequency=440:duration=1 -metadata comment="{in}" "{out}"';
            [y, w] = slc.synthesize("テスト", cfg);
            tc.verifyEqual(numel(y), cfg.sampleRate, AbsTol=cfg.sampleRate * 0.02);
            tc.verifyEmpty(w);                                       % 語の時刻は返さない
            cfg.ttsCommand = "echo";                                 % {in} / {out} がなければエラー
            tc.verifyError(@() slc.synthesize("テスト", cfg), ?MException);
        end

        function findTtsCommandOnThisPc(tc)
            % 入っている音声合成のツールを探す。Windows では探さない。見つかれば {in} / {out} 入りのコマンド
            [cmd, tool] = slc.findTtsCommand("ja");
            if ispc
                tc.verifyEqual(cmd, ""); return
            end
            tc.assumeNotEqual(cmd, "", "say・Open JTalk がありません");
            tc.verifyTrue(contains(cmd, "{in}") && contains(cmd, "{out}") && startsWith(cmd, tool));
            cfg = vs.defaultConfig(); cfg.ttsEngine = "command"; cfg.ttsCommand = cmd;
            tc.verifyGreaterThan(numel(slc.synthesize("テストです。", cfg)), cfg.sampleRate * 0.3);
        end

        function transcribeLocal(tc)
            % 文字起こし: コマンドを書く方法で {in} {out} {lang} を置き換え、結果を録音と組にする
            [st, ~] = system("ffmpeg -version");
            tc.assumeEqual(st, 0, "ffmpeg がありません");
            cfg = vs.defaultConfig(); cfg.asrEngine = "command";
            rec = fullfile(tc.Dir, "rec"); mkdir(rec);
            media = fullfile(rec, "lecture.m4a");
            system(sprintf('ffmpeg -v error -y -f lavfi -i sine=frequency=300:duration=2 "%s"', media));
            srt = "1\n00:00:00,000 --> 00:00:01,500\nテストです\n";
            if ispc
                % 内側に " を使わない (cmd の引用が閉じて --> の > がリダイレクトになるため)
                cfg.asrCommand = "powershell -NoProfile -Command ""[IO.File]::WriteAllText('{out}.srt', ('1','00:00:00,000 --> 00:00:01,500','{lang}','' -join [char]10))""";
            else
                cfg.asrCommand = "printf '" + srt + "' > ""{out}.srt""; test -s ""{in}""";
            end
            out = fullfile(tc.Dir, "transcripts");
            [R, ~, missing] = vs.findRecordings(string(rec), out);
            tc.verifyEmpty(R); tc.verifyEqual(missing, string(media));
            f = slc.transcribe(media, cfg, out);
            tc.verifyEqual(f, string(fullfile(out, "lecture.srt")));
            tc.verifyFalse(isfile(fullfile(out, "lecture_16k.wav")));          % 途中の WAV は消す
            copyfile(media, fullfile(rec, "lecture_video.mp4"));               % 同じ録音の動画 (Zoom は両方ある)
            [R, msgs, missing] = vs.findRecordings(string(rec), out);
            tc.verifyEqual(R.transcript, f);                                  % 録音と組になる
            tc.verifyEmpty(missing); tc.verifyEmpty(msgs);                    % 動画は「文字起こしがない」に数えない
            [exe, model] = slc.findWhisper(vs.defaultConfig());              % whisper.cpp がある PC だけ: 語の時刻まで
            jfk = fullfile(fileparts(fileparts(fileparts(exe))), "samples", "jfk.wav");
            if exe ~= "" && model ~= "" && isfile(jfk)
                cfg = vs.defaultConfig(); cfg.audioLang = "en"; cfg.asrEngine = "whispercpp";
                T = slc.readTranscript(slc.transcribe(jfk, cfg, out));
                tc.verifyGreaterThan(height(T.words), 10);
                tc.verifyTrue(contains(lower(join(T.cues.text)), "country"));
            end
        end

        function matlabWhisper(tc)
            % MATLAB の Whisper: 話している区間ごとに書き起こし、区間の端を文の時刻にする (日本語は語の時刻が返らない)
            cfg = vs.defaultConfig(); cfg.asrEngine = "matlab";
            tc.assumeTrue(slc.hasMatlabWhisper(cfg), "MATLAB の Whisper (サポートパッケージと Python の環境) がありません");
            pe = pyenv; [~, py] = slc.hasMatlabWhisper(cfg);
            tc.assumeTrue(pe.Status == "NotLoaded" || pe.Executable == py || pe.ExecutionMode == "OutOfProcess", ...
                "この MATLAB は別の Python を読み込んでいます (起動し直すと試せます)");
            tc.assumeNotEqual(slc.matlabWhisperModel(cfg.whisperModelSize), "", "Whisper のモデルがありません");
            c2 = cfg; c2.ttsEngine = "command"; c2.ttsCommand = slc.findTtsCommand("ja");
            tc.assumeNotEqual(c2.ttsCommand, "", "日本語の音声合成のコマンドがありません");
            fs = cfg.sampleRate; y = zeros(fs, 1); t = zeros(0, 2);
            for p = ["本日は画像復元について説明します。", "まず観測モデルを確認します。"]
                a = slc.synthesize(p, c2); t(end+1, :) = [numel(y), numel(y) + numel(a)] / fs; y = [y; a; zeros(round(1.5 * fs), 1)]; %#ok<AGROW>
            end
            f = fullfile(tc.Dir, "ja.wav"); audiowrite(f, y, fs);
            T = slc.readTranscript(slc.transcribe(f, cfg, fullfile(tc.Dir, "tr")));
            tc.verifyEqual(height(T.cues), 2);
            tc.verifyEqual(T.cues.start, t(:, 1), AbsTol=0.6);
            tc.verifyEqual(T.cues.end, t(:, 2), AbsTol=0.6);
            tc.verifyTrue(contains(T.cues.text(1), "画像復元"));
        end

        function bgmAndEffects(tc)
            % BGM と効果音 (1.10.0): MP4 の音声に重ね、Premiere 用 XML では A2 (BGM)・A3 (効果音を 1 つずつ) に置く
            [st, ~] = system("ffmpeg -version");
            tc.assumeEqual(st, 0, "ffmpeg がありません");
            cfg = vs.defaultConfig(); cfg.outDir = string(tc.Dir); cfg.voiceSource = "takes"; cfg.takeFallback = "silent";
            cfg.pointerMode = "semi"; cfg.width = 320; cfg.height = 180; cfg.subLangs = "none"; cfg.subTrack = false;
            tc.verifyFalse(vs.soundLayers(cfg), "既定では BGM も効果音もない");
            fs = 48000; t = (0:2 * fs - 1)' / fs;
            vs.writeTake(cfg, 1, [zeros(4800, 1); 0.05 * sin(2 * pi * 220 * t)], fs, [0.5 0.3 0.3; 1.5 0.7 0.6]);
            img = fullfile(tc.Dir, "s.png"); imwrite(255 * ones(180, 320, 3, "uint8"), img);
            S = slc.emptyScript(2); S.text = ["吹き込み"; ""];
            clips = vs.buildClips(S, [img; img], cfg, slc.readDict(""), fullfile(tc.Dir, "audio"));
            clips = slc.resolvePointers(clips, [], cfg);
            voice = cell2mat(arrayfun(@(c) audioread(c.wav), clips, UniformOutput=false));
            cfg.sfxTransition = "chime"; cfg.sfxPointer = "click";
            cfg.bgmFile = string(fullfile(tc.Dir, "song.wav"));
            audiowrite(cfg.bgmFile, 0.2 * sin(2 * pi * 330 * (0:fs - 1)' / fs), 44100);   % 1 秒の曲 (繰り返す)
            tc.verifyTrue(vs.soundLayers(cfg));
            [mix, bgm, sfx, ev] = vs.soundLayers(clips, cfg, voice);
            tc.verifyEqual(numel(mix), numel(voice));
            tc.verifyEqual([ev.name], ["click", "click", "chime"]);
            tc.verifyTrue(vs.soundLayers(setfield(vs.defaultConfig(), "sfxLevel", -18), ...
                struct(sounds={struct(t=1, name="pop")})), "セリフの [!名前] だけでも重ねる");
            tc.verifyEqual(ev(3).frame, clips(2).start);                                   % 2 枚目の始め
            tc.verifyEqual(ev(1).t, clips(1).pointer(1).t, AbsTol=1e-9);
            tc.verifyGreaterThan(rms(bgm(end - 2 * fs:end - fs)), 0);                     % 曲より長くても最後まで鳴る
            tc.verifyEqual(20 * log10(max(abs(sfx))), cfg.sfxLevel, AbsTol=0.5);
            files = vs.writeOutputs(clips, cfg, "all");
            [w, f2] = audioread(fullfile(tc.Dir, "presentation.wav"));
            tc.verifyEqual(f2, fs);
            tc.verifyEqual(w, mix, AbsTol=1e-4);                                          % MP4 の音声 = 重ねたもの
            x = readstruct(files(endsWith(files, ".xml")), FileType="xml");
            tr = x.sequence.media.audio.track;
            tc.verifyNumElements(tr, 3);                                                   % A1 声・A2 BGM・A3 効果音
            tc.verifyEqual(tr(2).clipitem.file.name, "bgm.wav");
            tc.verifyEqual(tr(2).clipitem.xEnd, x.sequence.duration);
            tc.verifyEqual([tr(3).clipitem.start], [ev.frame]);
            tc.verifyTrue(isfile(fullfile(tc.Dir, "sound", "sfx_chime.wav")));
            [b, fb] = audioread(fullfile(tc.Dir, "sound", "bgm.wav"));
            tc.verifyEqual(numel(b) / fb, x.sequence.duration / cfg.fps, AbsTol=1e-6);
        end

        function soundMarkersInScript(tc)
            % セリフの効果音の印 [!名前] (1.11.0): 読まずに、その位置の時刻に鳴らす。登録した音 (cfg.sfxDir) も使える
            cfg = vs.defaultConfig(); cfg.outDir = string(tc.Dir); cfg.voiceSource = "takes"; cfg.takeFallback = "silent";
            cfg.pointerMode = "off"; cfg.width = 320; cfg.height = 180; cfg.subLangs = "none";
            fs = 48000; t = (0:2 * fs - 1)' / fs;
            vs.writeTake(cfg, 1, [zeros(4800, 1); 0.05 * sin(2 * pi * 220 * t)], fs, zeros(0, 3));
            cfg.sfxDir = string(fullfile(tc.Dir, "sounds")); mkdir(cfg.sfxDir);
            audiowrite(fullfile(cfg.sfxDir, "door.wav"), 0.3 * sin(2 * pi * 500 * (0:fs / 4 - 1)' / fs), fs);
            img = fullfile(tc.Dir, "s.png"); imwrite(255 * ones(180, 320, 3, "uint8"), img);
            S = slc.emptyScript(2); S.text = ["[!door]あいうえお[!pop]かきくけこ"; "[!none]"];
            clips = vs.buildClips(S, [img; img], cfg, slc.readDict(""), fullfile(tc.Dir, "audio"));
            tc.verifyEqual(clips(1).text, "あいうえおかきくけこ");                       % 読まない・字幕に出ない
            tc.verifyEqual([clips(1).sounds.name], ["door", "pop"]);
            sp = clips(1).speech - clips(1).start / cfg.fps;
            tc.verifyEqual(clips(1).sounds(1).t, sp(1), AbsTol=0.02);                     % セリフの始め
            tc.verifyEqual(clips(1).sounds(2).t, mean(sp), AbsTol=0.05);                  % 語の時刻がないので文字数の比 (真ん中)
            [~, ~, sfx, ev] = vs.soundLayers(clips, cfg);
            tc.verifyEqual([ev.name], ["door", "pop"], "見つからない [!none] は鳴らさない");
            i0 = round(ev(1).t * fs) + 1;
            tc.verifyGreaterThan(rms(sfx(i0:i0 + fs / 8)), 0.01);
            % 印の無いスライドの試聴 (1.11.1): 前は効果音の一覧の name (0×0) と pos (1×0) の大きさが合わずエラー
            [~, ~, s0] = slc.parseMarkers("印の無いセリフ");
            cfg.sfxTransition = "chime";
            mix = vs.previewMix(0.05 * sin(2 * pi * 220 * t), 2, struct(padBefore=NaN, padAfter=NaN), cfg, ...
                Sounds=struct(pos=num2cell(zeros(1, 0)), name=reshape({s0.name}, 1, [])));
            tc.verifyGreaterThan(numel(mix), numel(t));
        end

        function previewWithSounds(tc)
            % 1 枚の試聴 (1.11.0): 動画と同じ前後の無音・効果音・BGM。BGM はタイムラインのそのスライドの位置から
            cfg = vs.defaultConfig(); fs = cfg.sampleRate; cfg.pointerMode = "semi";
            cfg.sfxTransition = "chime"; cfg.sfxPointer = "click";
            cfg.bgmFile = string(fullfile(tc.Dir, "song.wav"));
            song = 0.2 * sin(2 * pi * 330 * (0:4 * fs - 1)' / fs) .* ((0:4 * fs - 1)' < 2 * fs);   % 前半だけ鳴る 4 秒の曲
            audiowrite(cfg.bgmFile, song, fs);
            row = slc.emptyScript(1); y = 0.05 * ones(fs, 1);                                       % 声 1 秒
            [m, exact] = vs.previewMix(y, 2, row, cfg, TextLength=10, MarkPos=6, Sounds=struct(pos={1}, name={"pop"}));
            tc.verifyFalse(exact);
            tc.verifyEqual(numel(m) / fs, cfg.padBefore + 1 + cfg.padAfter, AbsTol=1 / cfg.fps);
            C = struct(start={0; 3 * cfg.fps; 6 * cfg.fps}, dur={3 * cfg.fps; 3 * cfg.fps; 3 * cfg.fps});   % 2 枚目は 3 秒目から
            m2 = vs.previewMix(y, 2, row, cfg, TextLength=10, Clips=C);
            tc.verifyLessThan(rms(m2(end - round(0.3 * fs):end)), 1e-6, "3 秒目からは曲の鳴らない後半 (位置が合っている)");
            cfg2 = cfg; cfg2.bgmFile = ""; cfg2.sfxTransition = "off"; cfg2.sfxPointer = "off";
            q = vs.previewMix(y, 1, row, cfg2, TextLength=10, Sounds=struct(pos={1}, name={"pop"}));
            i0 = round(cfg.padBefore * fs);
            tc.verifyGreaterThan(max(abs(q(i0:i0 + fs / 10))), 0.05 + 0.05, "セリフの始めに pop");
            tc.verifyEqual(q(1:i0 - 10), zeros(i0 - 10, 1), "1 枚目は切り替えの音なし");
        end

        function videoKeyFrames(tc)
            % MP4: 変わり目の画像だけを ffmpeg の concat に渡す。フレーム数が合い、音声が最後まで入る
            [st, ~] = system("ffmpeg -version");
            tc.assumeEqual(st, 0, "ffmpeg がありません");
            cfg = vs.defaultConfig(); cfg.outDir = string(tc.Dir); cfg.voiceSource = "takes"; cfg.takeFallback = "silent";
            cfg.pointerMode = "semi"; cfg.width = 320; cfg.height = 180; cfg.subLangs = "none"; cfg.subTrack = false;
            t = (0:2 * 48000 - 1)' / 48000;
            vs.writeTake(cfg, 1, [zeros(4800, 1); 0.05 * sin(2 * pi * 220 * t)], 48000, [0.5 0.3 0.3; 1.5 0.7 0.6]);
            img = fullfile(tc.Dir, "s.png"); imwrite(255 * ones(180, 320, 3, "uint8"), img);
            S = slc.emptyScript(2); S.text = ["吹き込み"; ""];
            clips = vs.buildClips(S, [img; img], cfg, slc.readDict(""), fullfile(tc.Dir, "audio"));
            clips = slc.resolvePointers(clips, [], cfg);                               % クリックの印は座標なので PDF は要らない
            tc.verifyNumElements(clips(1).pointer, 2);
            files = vs.writeOutputs(clips, cfg, "video");
            mp4 = files(endsWith(files, ".mp4"));
            [~, o] = system(sprintf('ffprobe -v error -count_frames -show_entries stream=codec_type,nb_read_frames,duration -of csv=p=0 "%s"', mp4));
            L = split(strtrim(string(o)), newline);
            v = split(L(startsWith(L, "video")), ","); a = split(L(startsWith(L, "audio")), ",");
            tc.verifyEqual(str2double(v(3)), sum([clips.dur]));                         % 繰り返した最後の画像を切る
            tc.verifyEqual(str2double(a(2)), sum([clips.dur]) / cfg.fps, AbsTol=0.05);  % 音声が切れない
            tc.verifyFalse(isfolder(fullfile(tc.Dir, "presentation_frames")));          % 途中の画像は消す
            % ポインタが動画に写っている (1.11.5: PNG と JPEG を混ぜた concat では、JPEG のポインタのコマが捨てられていた)
            pf = fullfile(tc.Dir, "frame.png");
            system(sprintf('ffmpeg -v error -y -ss 2 -i "%s" -frames:v 1 "%s"', mp4, pf));   % 1 回目のクリック (1 秒目) の後
            fr = imread(pf);
            red = fr(:, :, 1) > 180 & fr(:, :, 2) < 140 & fr(:, :, 3) < 140;
            tc.verifyGreaterThan(nnz(red), 3, "ポインタが出ている間の絵に赤い点");
            % 1 ファイルの HTML (1.12.0、cfg.htmlOutput): 絵・声・ポインタ・字幕のデータが入る
            html = files(endsWith(files, ".html"));
            tc.verifyNumElements(html, 1);
            txt = fileread(html);
            tok = regexp(txt, '<script id="data" type="application/json">(.*?)</script>', "tokens", "once");
            j = jsondecode(tok{1}); s1 = j.slides(1); if iscell(s1), s1 = s1{1}; end
            tc.verifyEqual(numel(j.slides), 2);
            tc.verifyTrue(startsWith(string(s1.img), "data:image/jpeg;base64,"));
            tc.verifyTrue(startsWith(string(s1.audio), "data:audio/"), "声が入る");
            tc.verifyGreaterThan(nnz(s1.ptr(:, 3) > 0), 5, "ポインタの位置 (0.1 秒ごと)");
            tc.verifyFalse(contains(txt, "http://") || contains(txt, "https://"), "外のファイルを読まない");
        end

        function localOnlyBlocksOutbound(tc)
            % 「ローカルだけで処理する」: OpenAI・クラウドの音声合成・外部 AI の依頼文を、関数の側でも止める
            cfg = vs.defaultConfig(); cfg.localOnly = true;
            if exist("openAIChat", "file")
                cfg.llmProvider = "openai";
                tc.verifyError(@() vs.llmChat("sys", cfg), "slc:localOnly");
            end
            cfg.ttsEngine = "microsoft";
            tc.verifyError(@() slc.synthesize("テスト", cfg), "slc:localOnly");
            tc.verifyError(@() vs.exportPrompt(slc.emptyScript(1), [], cfg, 1), "slc:localOnly");
        end

        function referenceScript(tc)
            % 参考セリフ: Zoom 形式の字幕 (話者名付き) とセリフの .md を読み、スライドに合う段落を選ぶ
            root = fileparts(fileparts(mfilename("fullpath")));
            P = vs.readReference(fullfile(root, "samples", "script", "sample_reference.vtt"));
            tc.verifyGreaterThan(numel(P), 1);
            tc.verifyFalse(any(contains(P, ["-->", "WEBVTT", "講師", "えーと", "あのー"])));  % 時刻・話者名・言いよどみを除く
            tc.verifyTrue(all(strlength(P) <= 220));
            [~, i] = vs.pickReference(P, ["正則化"; "行列 H の逆"], 300);
            tc.verifyTrue(any(contains(P(i), "正則化")));
            tc.verifyEqual(vs.pickReference(P, "まったく関係のない量子力学", 300), "");
            tc.verifyLessThanOrEqual(strlength(vs.pickReference(P, "画像復元 画像 雑音 正則化", 100)), 100);

            f = fullfile(tc.Dir, "ref.md");                       % セリフの形式は印を外して 1 スライド 1 段落
            writeText(f, ["# slide 1", "[*ウェーブレット変換]で多重解像度に分けます。", "# slide 2", "最後にまとめです。"]);
            P = vs.readReference(f);
            tc.verifyEqual(P, ["ウェーブレット変換で多重解像度に分けます。"; "最後にまとめです。"]);
            tc.verifyEqual(vs.pickReference(P, "ウェーブレット変換の多重解像度"), P(1));
            copyfile(fullfile(root, "samples", "script", "sample_reference.vtt"), tc.Dir);   % フォルダなら全部読む
            tc.verifyGreaterThan(numel(vs.readReference(tc.Dir)), 2);
        end
    end
end

function writeText(f, lines)
fid = fopen(f, "w", "n", "UTF-8");
fprintf(fid, "%s\n", lines);
fclose(fid);
end

function fakeCore(d, ver)
% 試しの SlideCore (+slc/version.m だけ) をパスの先頭に置く
writelines(["function v = version()"; "v = """ + ver + " (2026-01-01)"";"; "end"], fullfile(d, "+slc", "version.m"));
addpath(d); clear("slc.version");
end

function removeFakeCore(d)
if contains(path, d), rmpath(d); end
clear("slc.version");
if isfolder(d), rmdir(d, "s"); end
end
