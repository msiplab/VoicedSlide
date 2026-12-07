classdef VoicedSlideApp < handle
    % VOICEDSLIDEAPP  PDF スライドとセリフからナレーション付き動画を作るアプリ
    %
    %   app = VoicedSlideApp;
    %   app = VoicedSlideApp("slides.pdf");
    %
    %   1. 「PDF…」でスライドを選ぶ (出力先とセリフの既定パスも決まる)
    %   2. 「画像化」でスライドを PNG にする (Photoshop または pdftoppm)
    %   3. セリフを書く (手動) か、「自動生成」タブで下書き (半自動) / LLM (全自動) で作る
    %   4. セリフに [*語] を書くと、読み上げに合わせてレーザーポインタがその語を指す
    %   5. 「XML/SRT」で Premiere Pro 用のタイムラインと字幕を、「MP4」で動画を書き出す
    %
    %   処理本体は +vs パッケージ。使い方は MANUAL.md を参照。

    properties (Access = private)
        Cfg                       % 設定 (vs.defaultConfig)
        S                         % セリフ table (slc.readScript)
        D                         % 読み替え辞書 table (slc.readDict)
        Imgs = strings(0, 1)      % スライド画像のパス
        PageSize = zeros(0, 2)    % 各ページの [幅 高さ] (pt)
        Clips = []                % 直近の vs.makeTimeline の結果
        Ctx = []                  % 位置探し用の情報 (slc.pointerContext)。PDF・画像が変わると作り直す
        Sel = 1                   % 選択中のスライド
        EditLang = "ja"           % 編集中のセリフの言語 ("ja" / "en")
        ScriptSource = "file"     % セリフの元: "file" (.md / .csv) / "pdf" (tex で書いて PDF に添付) / "pptx" (PowerPoint のノート)。後の 2 つは表示だけ
        Env = []                  % 使える機能 (vs.checkEnvironment)。起動時とヘルプの「再確認」で調べる
        Ready = false             % 起動が終わったか (ログの描画に使う)
        Player                    % 試聴用 audioplayer
        SegSlides = false(0, 1)   % 録音から整理したとき、区間のあるスライド (区間のないスライドはセリフを編集できる)
        Recorder = []             % アフレコの audiorecorder (録音中だけ)
        RecSlide = 0              % 録音中のスライド
        RecClicks = zeros(0, 3)   % 録音中のクリック [録音の先頭からの秒, x, y]
        Meter = struct()          % 録音中の表示 (入力の大きさ・波形・スペクトログラム) の部品と状態
        Train = struct()          % 学習用の声を録る窓の状態 (窓・文・保存先・録音)
        MicWin = struct()         % マイクのテストの窓の状態
        LangDrop                  % 画面の言語を選ぶ欄 (ヘッダー)
        TrainJob = []             % 裏で動いている声の学習 (vs.trainStart の job)。学習用の声の窓を閉じても続く
        TrainTimer = []           % 学習の進み具合を見るタイマー (5 秒ごと)
        LastMicTest = []          % 最後のマイクのテスト (key = cfg.micName、headline、time)。学習用の声の窓に出す
        Dirty = false             % セリフに未保存の変更があるか
        SoundWarned = false       % 音が聞こえない PC のダイアログを出したか (起動中 1 回だけ)
        MicConfirmed = false      % マイクが使えない PC で「それでも録る」を選んだか (起動中はもう聞かない)
        Busy = false              % 処理中 (runStep の間)。同じ処理を重ねて始めない
        Cover = []                % 起動中の板 (slc.startCover。画面を作り終えたら消す)
    end

    properties (Access = private)   % UI
        Fig
        PdfLabel
        ScriptLabel
        OutLabel
        SlideTable
        Axes
        TextArea
        SlideLabel
        ClickLabel
        RecButton
        Btn = struct()            % 状態で有効・無効を切り替えるボタン (updateEnables)
        HelpFig = []              % ヘルプ画面 (開いていれば、テーマを合わせる)
        RateField
        PadBeforeField
        PadAfterField
        DictTable
        GenMethod
        GenTarget
        GenLang
        Log
        SettingFields = struct()
        Tabs                      % タブ (工程バーから移る)
        Steps = gobjects(0)       % 工程バー (① スライド 〜 ⑤ 出力)
        NextHint                  % 次にすることの案内
        SettingRows = struct([])  % 設定の行 (名前・水準・部品。関係する項目だけを見せる)
        SettingsGrid
        ShowAdvanced = false      % 設定の「詳細な設定も表示する」
    end

    methods
        function app = VoicedSlideApp(pdfFile, opts)
            % app = VoicedSlideApp              … 空の状態で起動
            % app = VoicedSlideApp("slides.pdf") … PDF を開いた状態で起動
            % app = VoicedSlideApp("slides.tex") … tex を組版して開く (セリフは \narration から)
            % app = VoicedSlideApp("slides.pptx") … PowerPoint で PDF にして開く (セリフはノートから)
            % app = VoicedSlideApp(Project="p.json") … プロジェクトを開いた状態で起動 (画面の言語を変えて開き直すとき)
            arguments
                pdfFile string = ""
                opts.Project string = ""
                opts.Position double = []
            end
            vsSetup(Quiet=true);                          % 共通の部品 SlideCore (+slc) をパスに
            % 画面の言語 (この PC の設定。アプリを開き直すと反映する)
            slc.uiLang(getpref("VoicedSlide", "uiLang", "ja"));
            app.Cfg = vs.defaultConfig();
            app.Cfg.uiLang = slc.uiLang();
            app.S = slc.emptyScript(0);
            app.D = slc.readDict("");
            app.buildUi();
            if ~isempty(opts.Position), app.Fig.Position = opts.Position; end
            app.refreshAll();
            app.checkEnv();                             % 使える機能を調べ、使えない選択肢を外す
            if opts.Project ~= ""                       % 開き直したとき: 前の状態 (PDF・セリフ・設定・出力先) に戻す
                app.openProjectFile(opts.Project);
            elseif endsWith(lower(pdfFile), ".tex")         % VoicedSlideApp("lecture.tex") … 組版して開く
                app.Cfg.texFile = slc.toAbs(pdfFile);
                app.runStep(@app.doRecompile);
            elseif endsWith(lower(pdfFile), ".pptx")    % VoicedSlideApp("lecture.pptx") … PDF にして開く
                app.Cfg.pptxFile = slc.toAbs(pdfFile);
                app.runStep(@app.doRecompile);
            elseif strlength(pdfFile) > 0
                app.setPdf(slc.toAbs(pdfFile));
            else
                app.log(tr("PDF を選んでください。"));
            end
            slc.endCover(app.Cover); app.Cover = [];       % 作っておいた画面を見せ、起動中の板を消す
            slc.guardButtons(app.Fig, ExcludeFcn=["onMicTest", "onClose"]);   % 押した直後の「お待ちください…」と二度押しの防ぎ
                                                                 % (マイクのテストは窓を閉じるまで戻らないので除く)
            app.Ready = true;
            scroll(app.Log, "bottom");
        end

        function delete(app)
            app.stopAudio();
            if ~isempty(app.TrainTimer) && isvalid(app.TrainTimer), stop(app.TrainTimer); delete(app.TrainTimer); end   % 学習そのものは続く
            if isvalid(app.Fig), delete(app.Fig); end
        end
    end

    %% ===== UI の構築 =====
    methods (Access = private)
        function buildUi(app)
            app.Fig = uifigure(Name="VoicedSlide " + vs.version(), Position=[80 60 1320 880], ...
                Icon=logoFile(), CloseRequestFcn=@(~, ~) app.onClose());
            theme(app.Fig, app.Cfg.theme);
            app.Fig.ThemeChangedFcn = @(~, ~) app.applyTheme();   % OS の切り替えにも合わせる (録音の欄の配色も)
            app.Fig.KeyPressFcn = @(~, e) app.onKey(e);          % Esc でスライドの印を消す
            app.Cover = slc.startCover(app.Fig, App="VoicedSlide", Logo=logoFile());   % 部品を作る間 (50 秒ほどの PC がある) に出す
            g = uigridlayout(app.Fig, [4 1], RowHeight={"fit", 46, "1x", 150}, Padding=[12 10 12 10], RowSpacing=8, Visible="off");

            app.buildHeader(g);                                  % 上: 題名・プロジェクト / スライド・セリフ・出力先のカード
            app.buildSteps(g);                                   % 工程バー (① スライド 〜 ⑤ 出力) と次の一手

            % --- 中央: スライド一覧 + タブ ---
            mid = uigridlayout(g, [1 2], ColumnWidth={300, "1x"}, Padding=0, ColumnSpacing=10);
            app.SlideTable = uitable(mid, ColumnName={"No", tr("秒"), tr("セリフ")}, ...
                ColumnWidth={36, 48, "auto"}, RowName={}, SelectionType="row", ...
                Multiselect="off", SelectionChangedFcn=@(~, e) app.onSelectSlide(e));
            app.Tabs = uitabgroup(mid);
            app.buildSlideTab(uitab(app.Tabs, Title=tr("スライド")));
            app.buildGenerateTab(uitab(app.Tabs, Title=tr("セリフを作る")));
            app.buildRecordingTab(uitab(app.Tabs, Title=tr("講義の録音から")));
            app.buildSettingsTab(uitab(app.Tabs, Title=tr("設定")));
            app.buildDictTab(uitab(app.Tabs, Title=tr("読み替え辞書")));

            % --- 下部: 実行 (工程の番号付き) + ログ ---
            bot = uigridlayout(g, [1 2], ColumnWidth={170, "1x"}, Padding=0, ColumnSpacing=10);
            btns = uigridlayout(bot, [5 1], RowSpacing=5, Padding=0);
            app.Btn.images = uibutton(btns, Text=tr("① 画像化"), ButtonPushedFcn=@(~, ~) app.runStep(@app.doImages), ...
                Tooltip=tr("PDF の各ページを画像にします"));
            app.Btn.audio = uibutton(btns, Text=tr("③ 音声生成"), ButtonPushedFcn=@(~, ~) app.runStep(@app.doAudio), ...
                Tooltip=tr("セリフを音声にし、長さとポインタの時刻を決めます"));
            app.Btn.xml = uibutton(btns, Text=tr("⑤ XML / SRT 出力"), ButtonPushedFcn=@(~, ~) app.runStep(@app.doXml), ...
                Tooltip=tr("Premiere Pro 用のタイムライン (XML) と字幕 (SRT) を出力先に書きます"));
            app.Btn.mp4 = uibutton(btns, Text=tr("⑤ MP4 書き出し"), ButtonPushedFcn=@(~, ~) app.runStep(@app.doVideo), ...
                Tooltip=tr("動画 (MP4) を出力先に書きます"));
            app.Btn.all = uibutton(btns, Text=tr("▶ すべて実行"), FontWeight="bold", FontSize=13, Tag="primaryFill", ...
                Tooltip=tr("① 画像化 → ③ 音声生成 → ⑤ 出力 (設定の「すべて実行で作るもの」) をまとめて行います"), ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doAll));
            app.Log = uitextarea(bot, Editable="off", FontName="Consolas", FontSize=11);
            app.applyTheme();
            app.refreshSettingsVisibility();
            % 処理 (runStep) を始めるボタンと工程バー: 処理中のクリックは順番待ちにせず捨てる (何度も押して、
            % 同じ処理が続けて何回も走らないように)。マイクのテストの［読み終えた］など、
            % 処理中に押すボタンには付けない
            for h = findall(app.Fig, Type="uibutton")'
                fn = h.ButtonPushedFcn;
                % (［マイクのテスト］［学習用の声を録る…］には付けない: 窓の中のボタンは、本体のボタンの処理の中で
                %  待つので、付けると窓のボタンが効かなくなる。押したらすぐ無効にする app.opening で 2 回押しを防ぐ)
                if isa(fn, "function_handle") && (contains(func2str(fn), "runStep") || contains(func2str(fn), "gotoStep"))
                    h.Interruptible = "off"; h.BusyAction = "cancel";
                end
            end
        end

        function buildHeader(app, g)
            % 1 行目: ロゴ・題名・バージョン / プロジェクト・ヘルプ。2 行目: スライド・セリフ・出力先の 3 枚のカード
            hd = uigridlayout(g, [2 1], RowHeight={30, 58}, Padding=0, RowSpacing=8);
            r1 = uigridlayout(hd, [1 10], ColumnWidth={30, "fit", "1x", 120, 110, 150, 140, 150, 90, 70}, Padding=0, ColumnSpacing=8);
            uiimage(r1, ImageSource=logoFile(), ScaleMethod="fit", Tooltip=tr("MSIP Lab (新潟大学)"), Tag="logo");
            uilabel(r1, Text="VoicedSlide", FontSize=18, FontWeight="bold", Tag="section");
            uilabel(r1, Text=vs.version() + tr("  ・  PDF とセリフからナレーション付きの講義動画を作ります"), Tag="muted", FontSize=11);
            % 画面の言語: 選んで［開き直す］(プロジェクトを開くの左に、選ぶ所と開き直すボタン)
            app.LangDrop = uidropdown(r1, Items=["🌐 日本語", "🌐 English"], ItemsData=["ja", "en"], Value=slc.uiLang(), ...
                Tooltip="画面の言語 / Display language", ValueChangedFcn=@(src, ~) app.onUiLang(src.Value));
            app.Btn.restart = uibutton(r1, Text=tr("↻ 開き直す"), Enable="off", ...
                Tooltip=tr("選んだ言語で VoicedSlide を開き直します (開いている PDF・セリフ・設定はそのまま)"), ...
                ButtonPushedFcn=@(~, ~) app.restartApp());
            app.Btn.openProject = uibutton(r1, Text=tr("プロジェクトを開く…"), ButtonPushedFcn=@(~, ~) app.guard(@() app.onOpenProject()), ...
                Tooltip=tr("保存した設定 (.json) を開きます"));
            app.Btn.saveProject = uibutton(r1, Text=tr("プロジェクト保存…"), ButtonPushedFcn=@(~, ~) app.guard(@() app.onSaveProject()), ...
                Tooltip=tr("PDF・セリフ・出力先・設定を .json に保存します"));
            uibutton(r1, Text=tr("ヘルプ / 使える機能"), ButtonPushedFcn=@(~, ~) app.guard(@() app.showHelp()), ...
                Tooltip=tr("この PC で使える機能の一覧と、バージョン"));
            uibutton(r1, Text=tr("？ 聞く"), ButtonPushedFcn=@(~, ~) app.onAskHelp(), ...
                Tooltip=tr("操作の質問に、マニュアルをもとに AI が答えます (PC の中の Ollama か ChatGPT・Claude)"));
            uibutton(r1, Text=tr("終了"), ButtonPushedFcn=@(~, ~) app.onClose(), ...   % 窓の × と同じ
                Tooltip=tr("VoicedSlide を閉じます (保存していないセリフがあれば、保存するか聞きます)"));
            r2 = uigridlayout(hd, [1 3], ColumnWidth={"1x", "1.4x", "1x"}, Padding=0, ColumnSpacing=10);
            [app.PdfLabel, b] = app.card(r2, tr("スライド (PDF・TeX・pptx)"), ...
                {"PDF…", @() app.onChoosePdf(), 70; tr("再読込"), @() app.runStep(@app.doRecompile), 60});
            app.Btn.openPdf = b(1); app.Btn.recompile = b(2);
            app.Btn.recompile.Tooltip = tr("TeX を組版し直す / PowerPoint のノートを読み直す");
            [app.ScriptLabel, b] = app.card(r2, tr("セリフ (ナレーションの原稿)"), ...
                {tr("読込…"), @() app.onLoadScript(), 60; tr("保存"), @() app.onSaveScript(false), 50; tr("名前を付けて…"), @() app.onSaveScript(true), 100});
            app.Btn.loadScript = b(1); app.Btn.saveScript = b(2); app.Btn.saveScriptAs = b(3);
            [app.OutLabel, b] = app.card(r2, tr("出力先 (動画・字幕・XML)"), {tr("出力先…"), @() app.onChooseOut(), 70});
            app.Btn.outDir = b(1);
        end

        function [lbl, bs] = card(app, parent, caption, specs)
            % 見出しとボタン、今の値を 1 枚にまとめたカード。specs は {ボタンの文字, 処理, 幅} の行
            pnl = uipanel(parent, BorderType="none", Tag="card");
            n = size(specs, 1);
            gg = uigridlayout(pnl, [2, n + 1], ColumnWidth=[specs(:, 3)', {"1x"}], RowHeight={14, 24}, ...
                Padding=[10 5 10 5], ColumnSpacing=6, RowSpacing=3, Tag="card");
            cap = uilabel(gg, Text=caption, FontSize=10.5, FontWeight="bold", Tag="section");
            cap.Layout.Row = 1; cap.Layout.Column = [1 n + 1];
            bs = gobjects(n, 1);
            for i = 1:n
                fcn = specs{i, 2};
                bs(i) = uibutton(gg, Text=specs{i, 1}, ButtonPushedFcn=@(~, ~) app.guard(fcn));
                bs(i).Layout.Row = 2; bs(i).Layout.Column = i;
            end
            lbl = uilabel(gg, Text=tr("(未設定)"), Tag="muted");
            lbl.Layout.Row = 2; lbl.Layout.Column = n + 1;
        end

        function buildSteps(app, g)
            % 工程バー: 5 つの段階の状態 (済 / 今ここ / まだ) と、次にすることの案内
            sb = uigridlayout(g, [1 7], ColumnWidth={"1x", "1x", "1x", "1x", "1x", 10, "2x"}, Padding=0, ColumnSpacing=6);
            names = [tr("① スライド"), tr("② セリフ"), tr("③ 音声"), tr("④ ポインタ"), tr("⑤ 出力")];
            app.Steps = gobjects(1, 5);
            for k = 1:5
                app.Steps(k) = uibutton(sb, Text=[names(k); ""], FontSize=11, WordWrap="on", Tag="step", ...
                    ButtonPushedFcn=@(~, ~) app.gotoStep(k));
            end
            uilabel(sb, Text="");
            app.NextHint = uilabel(sb, Text="", WordWrap="on", FontSize=12, Tag="hint", VerticalAlignment="center");
        end

        function gotoStep(app, k)
            % 工程バーを押したら: その段階の次の一手が 1 つのボタンに決まっていれば、それを実行する
            % (PDF を選ぶ・① 画像化・③ 音声生成・ポインタ確認・▶ すべて実行)。押せなければ理由を案内に出す。
            % 済んだ段階・書く作業 (② セリフ) は、タブに移ってやり方を案内に出す (押しても反応がないように見えないように)
            titles = string({app.Tabs.Children.Title});
            tab = [tr("スライド"), tr("セリフを作る"), tr("スライド"), tr("スライド"), tr("スライド")];
            app.Tabs.SelectedTab = app.Tabs.Children(titles == tab(k));
            how = [ ...
                tr("① スライド: ［PDF…］で PDF (または beamer の TeX・PowerPoint の pptx) を選び、［① 画像化］を押します。")
                tr("② セリフ: 左の一覧でスライドを選び、「スライド」タブの欄に書きます。「セリフを作る」タブで下書きを作ることもできます。[*語] と書くと、その語をポインタが指します。")
                tr("③ 音声: ［③ 音声生成］でセリフを音声にします。［▶ 試聴］で聞いて、読み方は「読み替え辞書」で直します。声の種類は「設定」の音声合成エンジン・音声で選びます。")
                tr("④ ポインタ: セリフの [*語] の位置を［ポインタ確認］で確かめます。図を指すには画像をクリックして [*x,y] を貼ります。モード・形・色は「設定」で選びます。")
                tr("⑤ 出力: ［▶ すべて実行］で、設定の「すべて実行で作るもの」(MP4 / Premiere 用 XML) を出力先に作ります。")];
            app.NextHint.Text = how(k);
            if app.Busy, return; end
            n = height(app.S); pdf = strlength(app.Cfg.pdfFile) > 0;
            imgs = n > 0 && numel(app.Imgs) == n;
            clips = n > 0 && numel(app.Clips) == n;
            act = ""; b = [];
            switch k
                case 1
                    if ~pdf, act = "pdf"; b = app.Btn.openPdf;
                    elseif ~imgs, act = "images"; b = app.Btn.images;
                    end
                case 2
                    if n > 0, app.Tabs.SelectedTab = app.Tabs.Children(titles == tr("スライド")); focus(app.TextArea); end
                case 3
                    if app.Cfg.voiceSource == "takes" && ~clips
                        app.NextHint.Text = tr("③ 音声 (自分の声で吹き込む): ［マイクのテスト］でマイクを確かめ、スライドごとに［● 録音］で吹き込みます。終わったら、もう一度ここを押すと［③ 音声生成］を実行します。");
                        if any(arrayfun(@(i) isfile(vs.takeFile(app.Cfg, i).wav), 1:n)), act = "audio"; b = app.Btn.audio; end
                    elseif ~clips, act = "audio"; b = app.Btn.audio;
                    end
                case 4
                    if n > 0 && app.Cfg.pointerMode ~= "off", act = "pointer"; b = app.Btn.checkPointer; end
                case 5
                    if pdf, act = "all"; b = app.Btn.all; end
            end
            if act == "", return; end
            if b.Enable == "off"                            % 押せない理由 (updateEnables のツールチップ)
                app.NextHint.Text = how(k) + tr("  今は押せません: ") + string(b.Tooltip);
                return
            end
            app.flash(b);
            switch act
                case "pdf",     app.guard(@() app.onChoosePdf());
                case "images",  app.runStep(@app.doImages);
                case "audio",   app.runStep(@app.doAudio);
                case "pointer", app.runStep(@app.doCheckPointer);
                case "all",     app.runStep(@app.doAll);
            end
        end

        function flash(app, b)
            % どのボタンを押したことになるかを示す (基調色で 0.6 秒塗る)
            if isempty(b) || ~isvalid(b), return; end
            old = {b.BackgroundColor, b.FontColor};
            th = slc.uiTheme(app.Fig.Theme.BaseColorStyle);
            b.BackgroundColor = th.fill; b.FontColor = th.onPrimary; drawnow;
            pause(0.6);
            if isvalid(b), b.BackgroundColor = old{1}; b.FontColor = old{2}; end
        end

        function refreshSteps(app)
            % 工程バーの状態と、次にすることの案内を今の状態から決める
            if isempty(app.Steps) || ~isvalid(app.Steps(1)), return; end
            n = height(app.S); pdf = strlength(app.Cfg.pdfFile) > 0;
            imgs = n > 0 && numel(app.Imgs) == n;
            txt = app.S.(slc.langVar(app.Cfg.audioLang)); nTxt = nnz(strlength(txt) > 0);
            clips = n > 0 && numel(app.Clips) == n;
            mp4 = isfile(fullfile(app.Cfg.outDir, "presentation.mp4")); xml = isfile(fullfile(app.Cfg.outDir, "presentation.xml"));
            done = false(1, 5); st = strings(1, 5);
            % ① スライド
            done(1) = imgs;
            if imgs, st(1) = sprintf(tr("%d 枚"), n); elseif pdf, st(1) = tr("画像化を押す"); else, st(1) = tr("PDF を選ぶ"); end
            % ② セリフ
            src = ""; if app.ScriptSource == "pdf", src = tr("TeX から・"); elseif app.ScriptSource == "pptx", src = tr("ノートから・"); elseif app.ScriptSource == "recording", src = tr("録音から・"); end
            done(2) = imgs && nTxt > 0;
            if n > 0, st(2) = src + sprintf(tr("%d / %d 枚"), nTxt, n); else, st(2) = tr("書く・作る"); end
            % ③ 音声
            voice = app.Cfg.voiceSource;
            if voice == "takes"
                nTake = 0; for i = 1:n, if isfile(vs.takeFile(app.Cfg, i).wav), nTake = nTake + 1; end, end
                st(3) = sprintf(tr("吹き込み %d / %d"), nTake, n);
            elseif voice == "recording", st(3) = tr("録音の区間");
            else, st(3) = vs.ttsModelName(app.Cfg);
            end
            done(3) = clips;
            if clips
                sec = sum([app.Clips.dur]) / app.Cfg.fps;
                st(3) = st(3) + sprintf(tr("・%d:%02d"), floor(sec / 60), round(mod(sec, 60)));
            elseif done(2), st(3) = tr("音声生成を押す");
            end
            % ④ ポインタ
            modes = struct(off=tr("なし"), manual=tr("手動"), semi=tr("半自動"), auto=tr("全自動"));
            st(4) = modes.(app.Cfg.pointerMode);
            done(4) = app.Cfg.pointerMode == "off" || clips;
            if clips && app.Cfg.pointerMode ~= "off"
                st(4) = st(4) + sprintf(tr("・%d 回"), sum(arrayfun(@(c) numel(c.pointer), app.Clips)));
            end
            % ⑤ 出力
            outs = struct(both=tr("MP4 と XML"), mp4="MP4", premiere="XML");
            done(5) = (mp4 || xml) && clips;
            if done(5)
                made = ["MP4", "XML"]; st(5) = join(made([mp4 xml]), tr("・")) + tr(" 済");
            elseif clips, st(5) = tr("すべて実行を押す");
            else, st(5) = outs.(app.Cfg.outputs);
            end
            now = find(~done, 1);
            th = slc.uiTheme(app.Fig.Theme.BaseColorStyle); card = cardColor(app.Fig);
            names = [tr("① スライド"), tr("② セリフ"), tr("③ 音声"), tr("④ ポインタ"), tr("⑤ 出力")];
            for k = 1:5
                b = app.Steps(k);
                b.Text = [names(k); st(k)];
                if done(k)
                    b.BackgroundColor = th.okFill; b.FontColor = th.okText; b.FontWeight = "normal";
                elseif k == now
                    b.BackgroundColor = th.fill; b.FontColor = th.onPrimary; b.FontWeight = "bold";
                else
                    b.BackgroundColor = card; b.FontColor = th.muted; b.FontWeight = "normal";
                end
            end
            % 次の一手
            ro = ismember(app.ScriptSource, ["pdf", "pptx"]);
            if ~pdf
                hint = tr("はじめに: ［PDF…］でスライドの PDF (または TeX・pptx) を選びます。");
            elseif ~imgs
                hint = tr("次は: ［① 画像化］を押して、スライドを画像にします。");
            elseif nTxt == 0
                if ro, hint = tr("セリフが読み込まれていません。TeX の \narration / PowerPoint のノートに書いて［再読込］します。");
                elseif voice == "recording", hint = tr("次は: 「講義の録音から」タブで録音を選び、［録音から整理］か［講義の内容から書き直す］を押します。");
                else, hint = tr("次は: セリフを書きます。左の一覧でスライドを選んで欄に書くか、「セリフを作る」タブで下書きを作ります。");
                end
            elseif voice == "takes" && ~clips
                hint = tr("次は: ［マイクのテスト］でマイクを確かめ、スライドごとに［● 録音］で吹き込みます。終わったら［③ 音声生成］。");
            elseif ~clips
                hint = tr("次は: ［③ 音声生成］で音声を作り、［▶ 試聴］で確かめます。読み方がおかしければ「読み替え辞書」へ。");
            elseif ~done(5)
                hint = tr("次は: ［▶ すべて実行］で動画を作ります (") + outs.(app.Cfg.outputs) + tr(")。ポインタは［ポインタ確認］で確かめられます。");
            else
                hint = tr("できあがりました: 出力先の presentation.mp4 / .xml を確かめてください。セリフや設定を直したら、もう一度［▶ すべて実行］。");
            end
            if app.Dirty && ~ro, hint = hint + tr("  (セリフが未保存です: ［保存］)"); end
            app.NextHint.Text = hint;
        end

        function applyTheme(app)
            % #008855 を基調にした色を、テーマ (ライト / ダーク) に合わせて塗る。背景・標準の文字はテーマに任せる
            th = slc.uiTheme(app.Fig.Theme.BaseColorStyle);
            set(findall(app.Fig, Tag="muted"), FontColor=th.muted);
            app.meterColors();
            set(findall(app.Fig, Tag="section"), FontColor=th.primary);
            set(findall(app.Fig, Tag="primaryButton"), BackgroundColor=th.primaryPale, FontColor=th.primary);
            set(findall(app.Fig, Tag="primaryFill"), BackgroundColor=th.fill, FontColor=th.onPrimary);
            card = cardColor(app.Fig);
            set(findall(app.Fig, Tag="card"), BackgroundColor=card);
            % スライドの一覧: ダークでは既定の縞の色だと字が読めないので、背景と字の色を合わせる
            if app.Fig.Theme.BaseColorStyle == "dark"
                app.SlideTable.BackgroundColor = [card; card * 0.85];
                app.SlideTable.ForegroundColor = [0.92 0.92 0.92];
            else
                app.SlideTable.BackgroundColor = [1 1 1; 0.95 0.97 0.96];
                app.SlideTable.ForegroundColor = [0.10 0.10 0.10];
            end
            set(findall(app.Fig, Type="uipanel", Tag="card"), ForegroundColor=th.primary);
            set(findall(app.Fig, Tag="line"), BackgroundColor=th.line);
            styleNotice(app.Fig, th);
            app.refreshSteps();
            set(findall(app.Fig, Type="uibutton", Tag="rec"), FontColor=th.rec, FontWeight="bold");   % 録音のボタンは赤い字
            setLogo(findall(app.Fig, Tag="logo"), th);
            if ~isempty(app.Recorder), recLook(app.RecButton, th, true); end
            if ~isempty(app.HelpFig) && isvalid(app.HelpFig), app.styleHelp(); end
        end

        function buildSlideTab(app, tab)
            g = uigridlayout(tab, [4 1], RowHeight={"1x", 24, 110, 26});
            top = uigridlayout(g, [1 2], ColumnWidth={"1x", 0}, Padding=0, ColumnSpacing=10);   % スライドと、録音中の表示 (右)
            app.Axes = uiaxes(top);
            app.Axes.XTick = []; app.Axes.YTick = [];
            app.Axes.XColor = "none"; app.Axes.YColor = "none";
            app.Axes.Toolbar.Visible = "off";
            disableDefaultInteractivity(app.Axes);
            app.Axes.ButtonDownFcn = @(~, ~) app.clearMarks();          % 画像の外をクリックすると印を消す
            cm = uicontextmenu(app.Fig);
            uimenu(cm, Text=tr("印を消す"), MenuSelectedFcn=@(~, ~) app.clearMarks());
            app.Axes.ContextMenu = cm;
            lbl = uigridlayout(g, [1 4], ColumnWidth={120, 90, 110, "1x"}, Padding=0);
            app.SlideLabel = uilabel(lbl, Text="", FontWeight="bold");
            uilabel(lbl, Text=tr("編集する言語"), HorizontalAlignment="right");
            uidropdown(lbl, Items=[tr("日本語"), "English"], ItemsData=["ja", "en"], Tag="editLang", ...
                ValueChangedFcn=@(src, ~) app.onEditLang(src.Value));
            app.ClickLabel = uilabel(lbl, Text=tr("画像をクリックすると、その位置の [*x,y] をコピーします (余白のクリック・右クリック・Esc で印を消す)"), ...
                Tag="muted", HorizontalAlignment="right");
            app.TextArea = uitextarea(g, FontSize=14, ...
                Placeholder=tr("このスライドのセリフ (空なら無音で表示)。[*語] でポインタがその語を指す"), ...
                ValueChangedFcn=@(~, ~) app.commitText());
            row = uigridlayout(g, [1 15], Padding=0, ColumnSpacing=4, ...
                ColumnWidth=ternary(slc.uiLang() == "en", ...      % 英語はボタンの名前が長い
                    {54, 54, 70, 62, 80, 76, 150, 100, "1x", 40, 46, 46, 46, 40, 46}, ...
                    {54, 54, 62, 62, 80, 98, 118, 88, "1x", 30, 46, 54, 46, 54, 46}));
            app.Btn.prev = uibutton(row, Text=tr("◀ 前"), ButtonPushedFcn=@(~, ~) app.select(app.Sel - 1));
            app.Btn.next = uibutton(row, Text=tr("次 ▶"), ButtonPushedFcn=@(~, ~) app.select(app.Sel + 1));
            app.Btn.preview = uibutton(row, Text=tr("▶ 試聴"), ButtonPushedFcn=@(~, ~) app.runStep(@app.doPreview));
            app.Btn.stop = uibutton(row, Text=tr("■ 停止"), ButtonPushedFcn=@(~, ~) app.stopAudio());
            app.RecButton = uibutton(row, Text=tr("● 録音"), Tag="rec", ...
                Tooltip=tr("自分の声で吹き込む: このスライドのセリフを読んで録ります。録音中にスライドをクリックすると、その時刻にポインタがそこを指します"), ...
                ButtonPushedFcn=@(~, ~) app.guard(@() app.onRecord()));
            app.Btn.micTest = uibutton(row, Text=tr("マイクのテスト"), ...
                Tooltip=tr("3 秒黙ってから、合図の音のあとに例文を読むと、雑音・声の大きさ・音割れ・帯域を調べて、録った声を再生します (保存しません)"), ...
                ButtonPushedFcn=@(~, ~) app.guard(@() app.onMicTest()));
            app.Btn.trainVoice = uibutton(row, Text=tr("学習用の声を録る…"), ...
                Tooltip=tr("セリフを 1 文ずつ表示して読み上げを録り、講師の声で学習する音声合成 (Style-Bert-VITS2 など) のデータにします。録った声はこの PC の中 (同期されないフォルダ) だけに保存します"), ...
                ButtonPushedFcn=@(~, ~) app.guard(@() app.onTrainVoice()));
            app.Btn.checkPointer = uibutton(row, Text=tr("ポインタ確認"), ButtonPushedFcn=@(~, ~) app.runStep(@app.doCheckPointer));
            uilabel(row, Text="");
            uilabel(row, Text=tr("話速"), HorizontalAlignment="right");
            app.RateField = app.slideField(row, "rate");
            uilabel(row, Text=tr("前の無音"), HorizontalAlignment="right");
            app.PadBeforeField = app.slideField(row, "padBefore");
            uilabel(row, Text=tr("後の無音"), HorizontalAlignment="right");
            app.PadAfterField = app.slideField(row, "padAfter");
            app.buildMeter(top);
        end

        function buildMeter(app, g)
            app.Meter = app.makeMeter(g, 2, "side");
            app.meterColors();
        end

        function M = makeMeter(~, g, at, where)
            % 録音中・マイクのテストのときだけ出す欄: 入力の大きさ (縦の棒) / 直近 5 秒の波形 / スペクトログラム (またはスペクトル)
            %   where = "below": g の at 行目に横に並べる (隠すときは高さ 0)
            %   where = "side" : g の at 列目に縦に並べる (スライドの横。隠すときは幅 0。スライドを小さくしないため)
            arguments
                ~
                g
                at double
                where string = "below"
            end
            if where == "side"
                mg = uigridlayout(g, [2 2], ColumnWidth={64, "1x"}, RowHeight={"1x", "1x"}, Padding=[0 2 0 0], RowSpacing=10, ColumnSpacing=8);
                mg.Layout.Row = 1; mg.Layout.Column = at;
            else
                mg = uigridlayout(g, [1 3], ColumnWidth={78, "1x", "1x"}, Padding=[0 2 0 0], ColumnSpacing=10);
                mg.Layout.Row = at; mg.Layout.Column = 1;
            end
            M = struct(grid=g, at=at, where=where);
            M.level = uiaxes(mg); M.wave = uiaxes(mg); M.spec = uiaxes(mg);
            if where == "side"
                M.level.Layout.Row = [1 2]; M.level.Layout.Column = 1;
                M.wave.Layout.Row = 1; M.wave.Layout.Column = 2;
                M.spec.Layout.Row = 2; M.spec.Layout.Column = 2;
            end
            for ax = [M.level, M.wave, M.spec]
                ax.Toolbar.Visible = "off"; disableDefaultInteractivity(ax);
                ax.FontSize = 8; ax.Box = "off"; ax.TickDir = "out"; ax.TitleHorizontalAlignment = "left";
                ax.XGrid = "on"; ax.YGrid = "on"; ax.GridAlpha = 0.12; ax.Layer = "top";
            end
            % 入力の大きさ: 目安の帯 (緑: 声の目安 -32〜-12、黄: -6〜-3、赤: -3〜0) の上に、縦の棒と、直近の最大の線
            hold(M.level, "on");
            M.zone = [patch(M.level, [0 1 1 0], [-32 -32 -12 -12], "g", EdgeColor="none", FaceAlpha=0.16), ...
                      patch(M.level, [0 1 1 0], [-6 -6 -3 -3], "y", EdgeColor="none", FaceAlpha=0.22), ...
                      patch(M.level, [0 1 1 0], [-3 -3 0 0], "r", EdgeColor="none", FaceAlpha=0.22)];
            M.bar = patch(M.level, [0.22 0.78 0.78 0.22], [-60 -60 -60 -60], "g", EdgeColor="none");
            M.hold = plot(M.level, [0.12 0.88], [-60 -60], LineWidth=2.5);
            hold(M.level, "off");
            M.level.XLim = [0 1]; M.level.YLim = [-60 0]; M.level.XTick = []; M.level.XGrid = "off";
            M.level.YTick = -60:12:0; ylabel(M.level, "dBFS");
            title(M.level, tr("入力"), FontWeight="bold", FontSize=9);
            % 波形: 直近 5 秒の包絡 (塗りつぶし)。±1 (音割れ) の線
            hold(M.wave, "on");
            M.env = patch(M.wave, NaN, NaN, "g", EdgeColor="none", FaceAlpha=0.85);
            M.clipLines = yline(M.wave, [-1 1], "--", LineWidth=1);
            hold(M.wave, "off");
            M.wave.YLim = [-1.08 1.08]; M.wave.XLim = [-5 0]; M.wave.YTick = [-1 -0.5 0 0.5 1];
            xlabel(M.wave, tr("秒")); title(M.wave, tr("波形 (直近 5 秒)"), FontWeight="bold", FontSize=9);
            % スペクトログラム: 直近 5 秒、0〜16 kHz
            M.img = imagesc(M.spec, [-5 0], [0 24], -120 * ones(256, 50));
            M.spec.YDir = "normal"; M.spec.CLim = [-110 -35]; M.spec.XGrid = "off"; M.spec.YGrid = "off";
            M.spec.XTick = -5:0; M.spec.YTick = 0:4:16;
            xlabel(M.spec, tr("秒")); ylabel(M.spec, "kHz");
            title(M.spec, tr("スペクトログラム"), FontWeight="bold", FontSize=9);
        end

        function meterIdle(app, M)
            % 場所を取っておく欄 (窓の中) を、録る前から空の表示・テーマの色にしておく
            old = app.Meter; app.Meter = M;
            app.meterShow(true, 48000);
            app.Meter = old;
        end

        function meterColors(app)
            % 欄の配色をテーマ (#008855 基調・ライト / ダーク) に合わせる
            M = app.Meter;
            if ~isfield(M, "level"), return; end
            th = slc.uiTheme(app.Fig.Theme.BaseColorStyle);
            dark = app.Fig.Theme.BaseColorStyle == "dark";
            if ~isvalid(M.level), return; end
            M.zone(1).FaceColor = th.primary; M.zone(2).FaceColor = [0.95 0.75 0.10]; M.zone(3).FaceColor = th.ngText;
            M.hold.Color = ternary(dark, [0.92 0.92 0.92], [0.20 0.20 0.20]);
            M.env.FaceColor = th.primary;
            set(M.clipLines, Color=th.ngText);
            colormap(M.spec, specMap(th.primary, dark));
        end

        function meterShow(app, on, fs)
            % 欄を出す / 隠す。出すときは表示の状態を初めに戻す
            M = app.Meter;
            if isfield(M, "keep") && M.keep                % 場所は取ってある (窓の中): 大きさを変えない
            elseif M.where == "side", M.grid.ColumnWidth{M.at} = ternary(on, 380, 0);
            else, M.grid.RowHeight{M.at} = ternary(on, 160, 0);
            end
            if ~on, return; end
            M.fs = fs; M.n = 0; M.peakHold = -60; M.holdT = 0; M.clipped = false;
            M.cols = -120 * ones(256, 50);
            fmax = min(16, fs / 2000);
            M.img.CData = M.cols; M.img.XData = [-5 0]; M.img.YData = [0 fs / 2000];
            M.spec.YLim = [0 fmax]; M.spec.XLim = [-5 0]; M.spec.XScale = "linear"; M.spec.YScale = "linear";
            M.spec.XTickMode = "manual"; M.spec.XTick = -5:0; M.spec.XTickLabelMode = "auto"; M.spec.YTick = 0:4:16;
            xlabel(M.spec, tr("秒")); ylabel(M.spec, "kHz"); title(M.spec, tr("スペクトログラム"), FontWeight="bold", FontSize=9);
            if isfield(M, "lines"), delete(M.lines); M = rmfield(M, "lines"); legend(M.spec, "off"); end
            M.img.Visible = "on";
            M.env.XData = NaN; M.env.YData = NaN;
            M.bar.YData = [-60 -60 -60 -60]; M.hold.YData = [-60 -60];
            title(M.level, tr("入力"), FontWeight="bold", FontSize=9);
            app.Meter = M;
            app.meterColors();
        end

        function meterUpdate(app, x)
            % 録った音 x (録音の始めから。int16 か -1〜1) で表示を新しくする
            M = app.Meter;
            if ~isfield(M, "fs"), return; end
            if isinteger(x), x = double(x) / 32768; end
            fs = M.fs; nNew = numel(x) - M.n;
            if nNew <= 0, return; end
            seg = x(max(1, numel(x) - round(0.1 * fs) + 1):end);
            pk = 20 * log10(max(max(abs(seg)), 1e-6));
            if any(abs(x(M.n + 1:end)) >= 0.99), M.clipped = true; end
            now_ = numel(x) / fs;
            if pk >= M.peakHold || now_ - M.holdT > 1, M.peakHold = pk; M.holdT = now_; end   % 直近の最大を 1 秒保つ
            th = slc.uiTheme(app.Fig.Theme.BaseColorStyle);
            c = th.primary;
            if pk > -6, c = [0.95 0.75 0.10]; end
            if pk > -3 || M.clipped, c = th.ngText; end
            v = max(pk, -60);
            M.bar.YData = [-60 -60 v v]; M.bar.FaceColor = c;
            M.hold.YData = [1 1] * max(M.peakHold, -60);
            title(M.level, ternary(M.clipped, tr("音割れ"), sprintf("%.0f dB", pk)), FontWeight="bold", FontSize=9, ...
                Color=ternary(M.clipped || pk > -3, th.ngText, th.primary));
            w = x(max(1, end - 5 * fs + 1):end);                                    % 直近 5 秒の包絡 (600 区切りの最大・最小)
            nb = 600; m = floor(numel(w) / nb);
            if m >= 1
                W = reshape(w(end - nb * m + 1:end), m, nb);
                t = ((1:nb) * m - numel(w)) / fs;
                M.env.XData = [t, fliplr(t)]; M.env.YData = [max(W, [], 1), fliplr(min(W, [], 1))];
            end
            nfft = 2048;                                                            % スペクトログラムに 1 列足す
            if numel(x) >= nfft
                f = abs(fft(x(end - nfft + 1:end) .* hann(nfft))).^2 / sum(hann(nfft).^2) / fs;
                col = 10 * log10(mean(reshape(f(1:1024), 4, 256), 1)' + 1e-20);
                M.cols = [M.cols(:, 2:end), col];
                M.img.CData = M.cols;
            end
            M.n = numel(x);
            app.Meter = M;
        end

        function meterSpectrum(app, r)
            % マイクのテストの結果: 雑音と声の平均のスペクトル (横: 周波数 (対数)、縦: dB)。声の高い音を調べる帯も塗る
            M = app.Meter;
            if ~isfield(r, "f"), return; end
            th = slc.uiTheme(app.Fig.Theme.BaseColorStyle);
            M.img.Visible = "off";
            ax = M.spec; k = r.f > 0;
            f = r.f(k) / 1000;
            hold(ax, "on");
            band = patch(ax, [9 16 16 9], [-140 -140 0 0], th.primary, EdgeColor="none", FaceAlpha=0.08, HandleVisibility="off");
            ln = plot(ax, f, r.noiseSpec(k), f, r.voiceSpec(k), LineWidth=1.3);
            ln(1).Color = th.muted; ln(2).Color = th.primary;
            hold(ax, "off");
            M.lines = [band; ln(:)];
            ax.XScale = "log"; ax.XLim = [0.05 min(20, f(end))];
            lo = min([r.noiseSpec(k); r.voiceSpec(k)], [], "omitnan"); hi = max(r.voiceSpec(k), [], "omitnan");
            if ~isfinite(hi), hi = max(r.noiseSpec(k)); end
            ax.YLim = [max(lo, hi - 90) - 5, hi + 5];
            ax.XTick = [0.05 0.1 0.2 0.5 1 2 5 10 20]; ax.XTickLabel = ["50", "100", "200", "500", "1k", "2k", "5k", "10k", "20k"];
            ax.XGrid = "on"; ax.YGrid = "on";
            xlabel(ax, "Hz"); ylabel(ax, "dB");
            title(ax, tr("スペクトル (雑音と声)"), FontWeight="bold", FontSize=9);
            legend(ax, ln, [tr("雑音"), tr("声")], Location="southwest", FontSize=8, Box="off");
            app.Meter = M;
        end

        function f = slideField(app, parent, var)
            % スライドごとの値。空欄なら全体設定を使う
            f = uieditfield(parent, "numeric", AllowEmpty="on", Value=[], ...
                Limits=[0 Inf], LowerLimitInclusive="off", Placeholder=tr("全体"), ...
                ValueChangedFcn=@(src, ~) app.onSlideParam(var, src.Value));
        end

        function [pnl, gg] = panel(~, parent, title, rows, cols)
            % 見出し付きのカード (中の格子を返す)
            pnl = uipanel(parent, Title=title, FontWeight="bold", FontSize=12, BorderType="none", Tag="card");
            gg = uigridlayout(pnl, [numel(rows), numel(cols)], RowHeight=rows, ColumnWidth=cols, ...
                Padding=[12 8 12 10], RowSpacing=6, ColumnSpacing=8, Tag="card");
        end

        function buildGenerateTab(app, tab)
            % セリフを作る: 下書き (テンプレート / LLM / 翻訳)、参考セリフ、外部の生成 AI、ポインタの印
            g = uigridlayout(tab, [3 2], ColumnWidth={"1x", "1x"}, RowHeight={"fit", "fit", "1x"}, Padding=[8 8 8 8], ColumnSpacing=10, RowSpacing=10);

            [p1, gg] = app.panel(g, tr("下書きを作る"), {24, 24, 24, 8, 30, "fit"}, {70, "1x"});
            p1.Layout.Row = [1 3]; p1.Layout.Column = 1;
            uilabel(gg, Text=tr("方法"), HorizontalAlignment="right");
            app.GenMethod = uidropdown(gg, ...
                Items=[tr("半自動: スライドの文字から下書き (テンプレート)"), tr("全自動: LLM でナレーションを作成"), ...
                       tr("翻訳の下書き: もう一方の言語のセリフを LLM で翻訳")], ...
                ItemsData=["template", "llm", "translate"]);
            app.GenMethod.UserData = struct(items={string(app.GenMethod.Items)}, data={string(app.GenMethod.ItemsData)});
            uilabel(gg, Text=tr("作る言語"), HorizontalAlignment="right");
            app.GenLang = uidropdown(gg, Items=[tr("日本語"), "English"], ItemsData=["ja", "en"], ...
                Tooltip=tr("翻訳は、もう一方の言語からこの言語へ訳します"));
            uilabel(gg, Text=tr("対象"), HorizontalAlignment="right");
            app.GenTarget = uidropdown(gg, ...
                Items=[tr("表示中のスライド"), tr("セリフが空のスライド"), tr("すべてのスライド (上書き)")], ...
                ItemsData=["current", "empty", "all"], Value="empty");
            sp = uilabel(gg, Text=""); sp.Layout.Column = [1 2];
            app.Btn.generate = uibutton(gg, Text=tr("セリフを作成"), FontWeight="bold", Tag="primaryFill", ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doGenerate));
            app.Btn.generate.Layout.Column = [1 2];
            h = uilabel(gg, Tag="muted", WordWrap="on", VerticalAlignment="top", Text=join([ ...
                tr("・半自動: スライドの文字から、[*語] の印の入った下書きを作ります。読みやすい文章に直して使います。"), ...
                tr("・全自動: LLM (設定の「LLM」。OpenAI か Ollama) が、です・ます調のナレーションを書きます。内容を必ず確かめてください。"), ...
                tr("・翻訳の下書き: もう一方の言語のセリフを LLM で訳します。"), ...
                tr("・手で書くときは「スライド」タブの欄に書きます。TeX・PowerPoint から読んだセリフは、ここでは変えられません。")], newline));
            h.Layout.Column = [1 2];

            [p2, gg] = app.panel(g, tr("参考セリフ (任意)"), {24, 24, "fit"}, {"1x", 76, 76});
            p2.Layout.Row = 1; p2.Layout.Column = 2;
            h = uieditfield(gg, "text", Placeholder=tr("過去の講義のセリフ・書き起こし (.md / .csv / .pdf / .vtt / .srt / .txt)"), ...
                ValueChangedFcn=@(src, ~) app.onSetting("refFile", src.Value));
            app.SettingFields.refFile = h;
            uibutton(gg, Text=tr("ファイル…"), ButtonPushedFcn=@(~, ~) app.guard(@() app.onChooseSettingFile("refFile", ...
                {"*.md;*.csv;*.pdf;*.vtt;*.srt;*.txt", tr("セリフ・書き起こし (*.md, *.csv, *.pdf, *.vtt, *.srt, *.txt)")})));
            uibutton(gg, Text=tr("フォルダ…"), ButtonPushedFcn=@(~, ~) app.guard(@() app.onChooseRefFolder()));
            app.Btn.showRef = uibutton(gg, Text=tr("表示中のスライドの参考を見る"), ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doShowReference));
            app.Btn.showRef.Layout.Column = [1 3];
            h = uilabel(gg, Tag="muted", WordWrap="on", Text=tr("全自動 (LLM) のとき、スライドに関係する部分を選んで LLM に渡します。いつもの説明の仕方に近いセリフになります。手で書くときの参考にもなります。"));
            h.Layout.Column = [1 3];

            [p3, gg] = app.panel(g, tr("外部の生成 AI に頼む (ChatGPT・Copilot など)"), {24, "fit"}, {"1x", "1x"});
            p3.Layout.Row = 2; p3.Layout.Column = 2;
            app.Btn.exportPrompt = uibutton(gg, Text=tr("依頼文を書き出す…"), ...
                Tooltip=tr("条件・スライドの文字・今のセリフを入れた依頼文を保存し、クリップボードにもコピーします"), ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doExportPrompt));
            app.Btn.importNarration = uibutton(gg, Text=tr("返事を取り込む"), Tooltip=tr("生成 AI の返事をコピーしてから押します (クリップボードから読みます)"), ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doImportNarration));
            h = uilabel(gg, Tag="muted", WordWrap="on", Text=tr("依頼文を貼り付け、返事をコピーして［返事を取り込む］。アドオンは要りません。依頼文のスライドの文字はそのサービスに送られます。"));
            h.Layout.Column = [1 2];

            [p4, gg] = app.panel(g, tr("ポインタの印 [*語]"), {24, "fit", 24, "fit", "1x"}, {"1x"});
            p4.Layout.Row = 3; p4.Layout.Column = 2;
            app.Btn.insertMarkers = uibutton(gg, Text=tr("[*語] を対象のスライドに自動で挿入"), ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doInsertMarkers));
            uilabel(gg, Tag="muted", WordWrap="on", Text=tr("スライドとセリフに共通する語に印を入れます。入れた後に、要らないものを消したり位置を直したりします。"));
            app.Btn.exportPointer = uibutton(gg, Text=tr("ポインタの時刻と位置を CSV に書き出し…"), ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doExportPointer));
            uilabel(gg, Tag="muted", WordWrap="on", Text=tr("③ 音声生成の後に。手動モード (設定) で使う指定ファイルの下書きになります。"));
        end

        function buildRecordingTab(app, tab)
            % 講義の録音から: 録音と文字起こし → 区間の整理 / 書き直し → 講師の声 (すべて PC の中で行う)
            g = uigridlayout(tab, [3 1], RowHeight={"fit", "fit", "1x"}, Padding=[8 8 8 8], RowSpacing=10);

            [~, gg] = app.panel(g, tr("1. 録音と文字起こし"), {24, "fit", 30}, {"1x", 76, 76, 150});
            h = uieditfield(gg, "text", Placeholder=tr("録音 (.m4a / .mp4 など) と文字起こし (.vtt / .srt / .json) のフォルダ。; で区切って複数"), ...
                ValueChangedFcn=@(src, ~) app.onSetting("recordings", src.Value));
            app.SettingFields.recordings = h;
            uibutton(gg, Text=tr("フォルダ…"), ButtonPushedFcn=@(~, ~) app.guard(@() app.onChooseRecordings("folder")));
            uibutton(gg, Text=tr("ファイル…"), ButtonPushedFcn=@(~, ~) app.guard(@() app.onChooseRecordings("files")));
            app.Btn.transcribe = uibutton(gg, Text=tr("文字起こし (Whisper)"), ...
                Tooltip=tr("文字起こしのない録音を、PC の中の Whisper で書き起こします (音声もテキストも外に出しません)"), ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doTranscribe));
            h = uilabel(gg, Tag="muted", WordWrap="on", Text=tr("録音と文字起こしは、名前の先頭が同じなら組になります。文字起こしがなければ［文字起こし］で作ります。同じフォルダに録画 (画面共有の動画) があると、映っていたスライドを手がかりにします。"));
            h.Layout.Column = [1 4];
            h = uilabel(gg, Text=tr("🔒 録音・文字起こし・学習した声は PC の外に出しません (LLM は Ollama のときだけ使います)"), Tag="section", FontSize=11);
            h.Layout.Column = [1 4];

            [~, gg] = app.panel(g, tr("2. セリフにする"), {30, "fit", 30, "fit"}, {"1x", "1x", "1x"});
            app.Btn.rewrite = uibutton(gg, Text=tr("講義の内容から書き直す (おすすめ)"), FontWeight="bold", Tag="primaryFill", ...
                Tooltip=tr("各スライドで講師が話した内容を集め、PC の中の LLM (Ollama) で筋の通ったセリフに書き直します。講師に似せた声で読むと、内容も話し方も講師に近くなります"), ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doRewrite));
            app.Btn.rewrite.Layout.Column = [1 3];
            h = uilabel(gg, Tag="muted", WordWrap="on", Text=tr("話した内容を筋の通ったセリフにして、音声合成 (講師の声で学習したモデルなど) で読みます。できたセリフは「スライド」タブで直せます。"));
            h.Layout.Column = [1 3];
            app.Btn.organize = uibutton(gg, Text=tr("録音から整理 (切り貼り)"), ...
                Tooltip=tr("講師本人の声の区間を、新しいスライドに沿って切り貼りします。音声合成は使いません"), ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doOrganize));
            app.Btn.fillSegments = uibutton(gg, Text=tr("空いたスライドを埋める"), ...
                Tooltip=tr("今の区間の表は残し、区間のないスライドだけを「録音」の欄の録音 (別の年度の講義など) で埋めて書き足します"), ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doFillSegments));
            app.Btn.loadSegments = uibutton(gg, Text=tr("区間の表を読み込む…"), Tooltip=tr("直した区間の表 (CSV) を読み込みます"), ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doLoadSegments));
            h = uilabel(gg, Tag="muted", WordWrap="on", Text=tr("切り貼りは本人の声のままですが、話のつながりが悪くなりやすいので、区間の表 (CSV) を確かめて直します。区間のないスライドはセリフを音声合成で読みます (設定)。"));
            h.Layout.Column = [1 3];

            [~, gg] = app.panel(g, tr("3. 講師の声に似せる"), {30, "fit", "fit", "1x"}, {"1x", "1x"});
            app.Btn.voiceSamples = uibutton(gg, Text=tr("声の見本を切り出す"), ...
                Tooltip=tr("区間の表の講師の声から、声を似せる音声合成 (GPT-SoVITS) の参照音声の候補 (4〜9 秒) を作ります"), ...
                ButtonPushedFcn=@(~, ~) app.runStep(@app.doVoiceSamples));
            uibutton(gg, Text=tr("学習用の声を録る…"), Tooltip=tr("セリフを 1 文ずつ読み上げて録り、講師の声で学習するデータにします (「スライド」タブにも同じボタンがあります)"), ...
                ButtonPushedFcn=@(~, ~) app.guard(@() app.onTrainVoice()));
            h = uilabel(gg, Tag="muted", WordWrap="on", VerticalAlignment="top", Text=join([ ...
                tr("・見本は「音声合成エンジン: 講義の声に似せる (GPT-SoVITS)」の参照音声に使います。学生の声が入っていないか、必ず聞いて確かめてください。"), ...
                tr("・講師の声で学習したモデル (Style-Bert-VITS2 など) は、設定の音声合成エンジンで選びます。モデルと学習用の声は公開・共有しないでください。")], newline));
            h.Layout.Column = [1 2];
            pn = privacyNotice(gg); pn.Layout.Column = [1 2];
        end

        function buildSettingsTab(app, tab)
            % 設定: 基本の項目だけを見せ、「詳細な設定も表示する」で残りを出す。音声合成エンジンなどに合わせて関係する項目だけを出す
            % 列: 名前, 見出し, 種類, 選択肢, 水準 ("basic" / "adv")
            items = {
                "",           tr("表示・言語"),         "header",   {}, "basic"
                "uiLang",     "画面の言語 / Language", "dropdown", {["日本語", "English"], ["ja", "en"]}, "basic"
                "theme",      tr("画面の明るさ"),        "dropdown", {[tr("OS・MATLAB に合わせる"), tr("ライト"), tr("ダーク")], ["auto", "light", "dark"]}, "basic"
                "audioLang",  tr("音声の言語"),         "dropdown", {[tr("日本語 (セリフの日本語を読む)"), tr("English (セリフの英語を読む)")], ["ja", "en"]}, "basic"
                "subLangs",   tr("字幕の言語"),         "dropdown", {[tr("日本語"), "English", tr("日本語と English"), tr("なし")], ["ja", "en", "ja,en", "none"]}, "basic"
                "subTrack",   tr("MP4 に字幕トラックを入れる"), "check", {}, "adv"
                "localOnly",  tr("ローカルだけで処理する"), "check", {}, "basic"
                "",           tr("音声"),              "header",   {}, "basic"
                "voiceSource", tr("音声の元"),          "dropdown", {[tr("音声合成 (セリフを読み上げる)"), tr("過去の講義の録音 (「録音から整理」の区間)"), tr("自分の声で吹き込む (スライドごとに録る)")], ["tts", "recording", "takes"]}, "basic"
                "ttsEngine",  tr("音声合成エンジン"), "dropdown", {[tr("Windows 標準 (System.Speech: 女性 Haruka)"), tr("Windows 新音声 (WinRT: 男性 Ichiro・女性 Haruka / Ayumi)"), tr("Microsoft (クラウド)"), tr("Google (クラウド)"), tr("外部コマンド (say・Open JTalk など)"), tr("講義の声に似せる (GPT-SoVITS。PC の中)"), tr("講師の声で学習した日本語向けの音声 (Style-Bert-VITS2。PC の中)"), tr("英語の音声 (Kokoro。PC の中)"), tr("日本語の音声 (Open JTalk / pyopenjtalk。PC の中。男性 M001・女性 Mei)")], ["windows", "winrt", "microsoft", "google", "command", "sovits", "sbv2", "kokoro", "pyopenjtalk"]}, "basic"
                "voice",      tr("音声"),              "voice",    {}, "basic"
                "cloudOptions", tr("クラウドのオプション"), "text", {}, "basic"
                "ttsCommand", tr("外部コマンド"),        "text",     {}, "basic"
                "sovitsRef",  tr("参照音声 (声を似せる元)"), "file",   {"*.wav"}, "basic"
                "sovitsVersion", tr("GPT-SoVITS の版"),  "dropdown", {[tr("v2ProPlus (声質が近い)"), "v2Pro", "v4 (48 kHz)", "v2"], ["v2ProPlus", "v2Pro", "v4", "v2"]}, "basic"
                "sovitsFlatten", tr("抑揚の倍率 (小さいほど穏やか)"), "number", [0.1 1], "basic"
                "sovitsModel", tr("学習した声のモデル (SoVITS, .pth)"), "file", {"*.pth"}, "basic"
                "sovitsGpt",  tr("学習した話し方のモデル (GPT, .ckpt)"), "file", {"*.ckpt"}, "basic"
                "sovitsRoot", tr("GPT-SoVITS の場所 (空なら探す)"), "text", {}, "adv"
                "sbv2Model",  tr("Style-Bert-VITS2 のモデル (.safetensors)"), "file", {"*.safetensors"}, "basic"
                "sbv2Intonation", tr("抑揚の倍率 (Style-Bert-VITS2)"), "number", [0.1 2], "basic"
                "sbv2Length", tr("話す長さの倍率 (Style-Bert-VITS2。大きいほどゆっくり)"), "number", [0.5 2], "basic"
                "sbv2Style",  tr("話し方のスタイル (Style-Bert-VITS2。空なら Neutral)"), "text", {}, "basic"
                "sbv2StyleWeight", tr("スタイルの強さ (Style-Bert-VITS2)"), "number", [0 10], "basic"
                "sbv2Root",   tr("Style-Bert-VITS2 の場所 (空なら探す)"), "text", {}, "adv"
                "ojtVoice",   tr("Open JTalk の声"), "dropdown", ojtVoiceItems(), "basic"
                "kokoroVoice", tr("Kokoro の声 (英語)"), "dropdown", kokoroVoiceItems(), "basic"
                "kokoroRoot", tr("Kokoro の場所 (空なら探す)"), "text", {}, "adv"
                "rate",       tr("全体の話速 (倍)"),   "number",   [0.5 2], "basic"
                "voiceBright", tr("声を明るく (dB)"),  "number", [0 12], "adv"
                "padBefore",  tr("前の無音 (秒)"),     "number",   [0 10], "adv"
                "padAfter",   tr("後の無音 (秒)"),     "number",   [0 10], "adv"
                "silentDur",  tr("セリフなしの表示 (秒)"), "number", [0.1 60], "adv"
                "",           tr("マイク・自分の声で吹き込む"), "header", {}, "basic"
                "micName",    tr("マイク (吹き込み・マイクのテスト)"), "dropdown", micOptions(), "basic"
                "takeFallback", tr("吹き込んでいないスライド"), "dropdown", {[tr("音声合成で読む"), tr("無音")], ["tts", "silent"]}, "basic"
                "trainText",  tr("学習用の声で読む文"), "dropdown", {[tr("セリフ (無ければ組み込みの文)"), tr("セリフ"), tr("組み込みの文 (100 文)")], ["auto", "script", "builtin"]}, "basic"
                "",           tr("過去の講義の録音"),   "header",   {}, "basic"
                "recMaxSec",  tr("1 枚の最大の長さ (秒)"), "number", [5 1800], "basic"
                "recFallback", tr("区間のないスライド"), "dropdown", {[tr("セリフを音声合成で読む"), tr("無音")], ["tts", "silent"]}, "basic"
                "recReview",  tr("区間の見直し (LLM が Ollama のとき)"), "dropdown", {[tr("する"), tr("しない")], ["auto", "off"]}, "adv"
                "recVideo",   tr("録画に映ったスライドを使う"), "dropdown", {[tr("使う"), tr("使わない")], ["auto", "off"]}, "adv"
                "recDraft",   tr("セリフのないスライドの説明文 (録音から整理)"), "dropdown", {[tr("自動 (LLM があれば LLM、なければ定型文)"), tr("LLM で作る"), tr("定型文"), tr("作らない")], ["auto", "llm", "template", "none"]}, "adv"
                "recVideoOnly", tr("録画に映っていなかった文は使わない"), "check", {}, "adv"
                "recVideoMinScore", tr("録画の場面とスライドの一致の下限 (点)"), "number", [0 100], "adv"
                "recEmbed",   tr("意味の近さ (Ollama の埋め込み) を使う"), "dropdown", {[tr("使う"), tr("使わない")], ["auto", "off"]}, "adv"
                "embedModel", tr("埋め込みモデル (Ollama)"), "text", {}, "adv"
                "",           tr("文字起こし (録音から整理)"), "header", {}, "adv"
                "asrEngine",  tr("文字起こしの方法"),   "dropdown", {[tr("自動 (whisper.cpp があればそれ、なければ MATLAB の Whisper)"), tr("MATLAB の Whisper (Audio Toolbox)"), "whisper.cpp", tr("コマンドを書く")], ["auto", "matlab", "whispercpp", "command"]}, "adv"
                "whisperModelSize", tr("MATLAB の Whisper のモデル"), "dropdown", {[tr("large (正確)"), "medium", "small", "base", tr("tiny (速い)")], ["large", "medium", "small", "base", "tiny"]}, "adv"
                "whisperPython", tr("MATLAB の Whisper が使う Python (空なら専用の環境)"), "file", {"*"}, "adv"
                "whisperCpp", tr("whisper-cli のパス"), "text",     {}, "adv"
                "whisperModel", tr("Whisper のモデル"),  "file",     {"*.bin"}, "adv"
                "whisperVad", tr("VAD のモデル (whisper.cpp。空なら探す)"), "file", {"*.bin"}, "adv"
                "asrCommand", tr("文字起こしのコマンド"), "text",    {}, "adv"
                "asrLang",    tr("文字起こしの言語 (空なら音声の言語)"), "text", {}, "adv"
                "",           tr("レーザーポインタ"),   "header",   {}, "basic"
                "pointerMode", tr("ポインタのモード"),  "dropdown", {[tr("なし"), tr("手動 (指定ファイル)"), tr("半自動 (セリフ中の [*語])"), tr("全自動 ([*語] を自動で補う)")], ["off", "manual", "semi", "auto"]}, "basic"
                "pointerFile", tr("指定ファイル (手動)"), "file",   {"*.csv"}, "basic"
                "pointerShape", tr("ポインタの形"),     "dropdown", {[tr("光点"), tr("輪 (語を囲む)"), tr("下線 (蛍光ペン)"), tr("矢印"), tr("スポットライト (まわりを暗く)")], ["dot", "ring", "underline", "arrow", "spotlight"]}, "basic"
                "pointerColor", tr("ポインタの色"),     "dropdown", {[tr("赤"), tr("橙 (MSIP Lab)"), tr("緑 (MSIP Lab)"), tr("青 (MSIP Lab)"), tr("黄")], ["red", "orange", "green", "blue", "yellow"]}, "basic"
                "pointerOutput", tr("載せ方"),          "dropdown", {[tr("MP4 に描き込む"), tr("Premiere の V2 トラック (透過 PNG)"), tr("両方")], ["mp4", "premiere", "both"]}, "adv"
                "pointerHold", tr("1 回の表示 (秒)"),   "number",   [0.2 30], "adv"
                "pointerSize", tr("ポインタの大きさ (px)"), "number", [4 100], "adv"
                "useOcr",     tr("見つからないとき OCR で探す"), "check", {}, "adv"
                "",           tr("セリフの自動生成 (LLM)"), "header", {}, "basic"
                "llmProvider", "LLM",              "dropdown", {[tr("OpenAI (要 API キー)"), tr("Ollama (ローカル)")], ["openai", "ollama"]}, "basic"
                "llmModel",   tr("モデル名"),           "text",     {}, "basic"
                "",           tr("効果音・BGM"),        "header",   {}, "basic"
                "sfxTransition", tr("スライドの切り替えの効果音"), "dropdown", {[tr("なし"), tr("チャイム"), tr("クリック"), tr("ポン")], ["off", "chime", "click", "pop"]}, "basic"
                "sfxPointer", tr("ポインタが出るときの効果音"), "dropdown", {[tr("なし"), tr("クリック"), tr("ポン"), tr("チャイム")], ["off", "click", "pop", "chime"]}, "basic"
                "sfxLevel",   tr("効果音の大きさ (dBFS。ピーク)"), "number", [-60 0], "basic"
                "sfxDir",     tr("効果音のフォルダ (セリフの [!名前] で鳴らす自分の音)"), "folder", {}, "basic"
                "bgmFile",    tr("BGM の音声ファイル (空なら BGM なし)"), "file", {"*.wav;*.mp3;*.m4a;*.aif;*.aiff;*.flac"}, "basic"
                "bgmLevel",   tr("BGM の大きさ (dBFS。声は約 -20)"), "number", [-60 -6], "basic"
                "bgmDuck",    tr("話している間に BGM を下げる量 (dB)"), "number", [0 40], "basic"
                "bgmFade",    tr("BGM の始めと終わりのフェード (秒)"), "number", [0 30], "adv"
                "bgmLoop",    tr("曲が短ければ繰り返す"), "check", {}, "adv"
                "",           tr("出力"),              "header",   {}, "basic"
                "outputs",    tr("「すべて実行」で作るもの"), "dropdown", {[tr("MP4 (ffmpeg) と Premiere 用 XML"), tr("MP4 だけ (ffmpeg)"), tr("Premiere 用 XML だけ")], ["both", "mp4", "premiere"]}, "basic"
                "synthBadge", tr("合成音声の印 (MP4)"),  "dropdown", {[tr("いつも (合成音声のスライドの右上に)"), tr("講師の声と混ざるときか、講師の声に似せたときだけ"), tr("出さない")], ["all", "mixed", "off"]}, "basic"
                "fps",        tr("フレームレート"),     "dropdown", {["24", "25", "30", "60"], [24 25 30 60]}, "adv"
                "width",      tr("横幅 (px)"),         "number",   [16 7680], "adv"
                "height",     tr("縦幅 (px)"),         "number",   [16 4320], "adv"
                "sampleRate", tr("音声のサンプリング周波数 (Hz)"), "dropdown", {["44100", "48000"], [44100 48000]}, "adv"
                "videoCrf",   tr("動画の画質 (CRF。小さいほど高画質で大きい)"), "number", [0 51], "adv"
                "audioBitrate", tr("音声のビットレート (kbps)"), "number", [32 320], "adv"
                "synthBadgeModel", tr("印にモデルの名前も載せる"), "check", {}, "adv"
                "synthBadgeText", tr("印の文字 (空なら「合成音声: モデル」)"), "text", {}, "adv"
                "srtMaxChars", tr("字幕 1 枚の最大文字数 (日本語)"), "number", [5 200], "adv"
                "srtMaxCharsEn", tr("字幕 1 枚の最大文字数 (英語)"), "number", [10 300], "adv"
                "htmlOutput", tr("MP4 と一緒に 1 ファイルの HTML も作る"), "check", {}, "basic"
                "htmlTitle",  tr("HTML の題 (空なら PDF の名前)"), "text", {}, "adv"
                "htmlJpegQuality", tr("HTML のスライドの画質 (JPEG 1〜100)"), "number", [1 100], "adv"
                "htmlMp3Kbps", tr("HTML の声の MP3 (kbps)"), "number", [16 320], "adv"
                "",           tr("外部ツール"),         "header",   {}, "adv"
                "converter",  tr("PDF の画像化"),       "dropdown", {["Photoshop", "pdftoppm (Poppler)"], ["photoshop", "pdftoppm"]}, "adv"
                "pdftoppm",   tr("pdftoppm のパス"),    "text",     {}, "adv"
                "pdftotext",  tr("pdftotext のパス"),   "text",     {}, "adv"
                "ffmpeg",     tr("ffmpeg のパス"),      "text",     {}, "adv"
                };
            n = size(items, 1);
            g = uigridlayout(tab, [n + 2, 3], ColumnWidth={230, 480, "1x"}, ...
                RowHeight=[{28}, repmat({24}, 1, n), {"1x"}], Scrollable="on", Padding=[8 8 8 8], RowSpacing=5);
            app.SettingsGrid = g;
            top = uigridlayout(g, [1 4], ColumnWidth={"fit", "1x", "fit", "fit"}, Padding=0, ColumnSpacing=12);
            top.Layout.Row = 1; top.Layout.Column = [1 3];
            uicheckbox(top, Text=tr("詳細な設定も表示する"), Value=false, ...
                ValueChangedFcn=@(src, ~) app.onShowAdvanced(src.Value));
            uilabel(top, Text=tr("ふだん使う項目だけを表示しています。音声合成エンジンや音声の元に合わせて、関係する項目が出ます。設定は［プロジェクト保存…］で保存されます。"), Tag="muted", WordWrap="on");
            uibutton(top, Text=tr("アドオン…"), ButtonPushedFcn=@(~, ~) app.onAddons(), ...
                Tooltip=tr("アドオン (TeX のテーマ・設定の値などをまとめたフォルダ) を足す・外す。AnimatedSlide・RefactoredSlide と共通です"));
            uibutton(top, Text=slc.tr("署名…"), ButtonPushedFcn=@(~, ~) app.onSigning(), Tooltip=slc.tr("書き出したファイルに署名を付ける設定と、署名の鍵 (作る・選ぶ・指紋・確かめる)。3 つのアプリで共通です"));
            rows = struct([]);
            for k = 1:n
                [name, caption, kind, opt, level] = items{k, :};
                r = struct(row=k + 1, name=string(name), level=string(level), header=kind == "header", label=[], ctrl=[]);
                if kind == "header"
                    hg = uigridlayout(g, [2 1], RowHeight={"1x", 2}, Padding=[0 6 0 0], RowSpacing=2);
                    hg.Layout.Row = k + 1; hg.Layout.Column = [1 3];
                    uilabel(hg, Text=caption, FontWeight="bold", FontSize=12, Tag="section");
                    uipanel(hg, BorderType="none", Tag="line");
                    r.label = hg;
                    rows = [rows, r]; %#ok<AGROW>
                    continue
                end
                [short, tip] = settingCaption(caption);    % 長い名前は短くし、説明はツールチップに (欠けないように)
                r.label = uilabel(g, Text=short, HorizontalAlignment="right", Tooltip=tip);
                r.label.Layout.Row = k + 1; r.label.Layout.Column = 1;
                cb = @(src, ~) app.onSetting(name, src.Value);
                switch kind
                    case "dropdown"
                        % すべての選択肢を UserData に残しておき、使えるものだけを表示する (applyAvailability)
                        h = uidropdown(g, Items=opt{1}, ItemsData=opt{2}, ValueChangedFcn=cb, ...
                            UserData=struct(items=opt{1}, data=opt{2}));
                        ctrl = h;
                    case "voice"                 % 項目はエンジンに合わせて refreshVoices で入れる
                        h = uidropdown(g, Items={}, ValueChangedFcn=cb); ctrl = h;
                    case "number"
                        h = uieditfield(g, "numeric", Limits=opt, ValueChangedFcn=cb); ctrl = h;
                    case "text"
                        h = uieditfield(g, "text", ValueChangedFcn=cb); ctrl = h;
                    case "check"
                        h = uicheckbox(g, Text="", ValueChangedFcn=cb); ctrl = h;
                    case "file"
                        fg = uigridlayout(g, [1 2], ColumnWidth={"1x", 40}, Padding=0);
                        h = uieditfield(fg, "text", ValueChangedFcn=cb);
                        uibutton(fg, Text="…", ButtonPushedFcn=@(~, ~) app.guard(@() app.onChooseSettingFile(name, opt{1})));
                        ctrl = fg;
                    case "folder"
                        fg = uigridlayout(g, [1 2], ColumnWidth={"1x", 40}, Padding=0);
                        h = uieditfield(fg, "text", ValueChangedFcn=cb);
                        uibutton(fg, Text="…", ButtonPushedFcn=@(~, ~) app.guard(@() app.onChooseSettingFolder(name)));
                        ctrl = fg;
                end
                ctrl.Layout.Row = k + 1; ctrl.Layout.Column = 2;
                if tip ~= "" && isprop(h, "Tooltip"), h.Tooltip = tip; end
                r.ctrl = ctrl;
                app.SettingFields.(name) = h;
                if name == "micName"                     % 開くたびに一覧を読み直す (後からつないだマイクも出す)
                    h.DropDownOpeningFcn = @(src, ~) app.fillMics(src);
                end
                rows = [rows, r]; %#ok<AGROW>
            end
            app.SettingRows = rows;
            app.SettingFields.cloudOptions.Placeholder = tr("例: VoiceName=ja-JP-NanamiNeural");
            app.SettingFields.cloudOptions.Tooltip = ...
                tr("speechClient の setOptions に渡す 名前=値 を ; 区切りで指定 (doc speechClient)");
            app.SettingFields.ttsCommand.Placeholder = tr("例: say -v Kyoko --data-format=LEI16@22050 -o ""{out}"" -f ""{in}""");
            app.SettingFields.ttsCommand.Tooltip = ...
                tr("{in} は読み上げるテキスト (UTF-8) のファイル、{out} は書き出す WAV に置き換わります (MANUAL.md 付録 A)");
            app.SettingFields.llmModel.Placeholder = tr("OpenAI 例: gpt-4o-mini / Ollama: ollama list で表示される名前 (必須)");
            app.SettingFields.localOnly.Text = tr("PC の外に送らない (OpenAI・クラウドの音声合成・外部の生成 AI を使わない)");
            app.SettingFields.subTrack.Text = tr("再生ソフトで表示・非表示を切り替えられる字幕");
            app.SettingFields.useOcr.Text = tr("PDF の文字で見つからないとき、画像の文字認識で探す");
            app.SettingFields.synthBadgeModel.Text = tr("例: 合成音声: Style-Bert-VITS2 JP-Extra");
            app.SettingFields.sfxDir.Tooltip = tr("このフォルダの音声ファイル (WAV・MP3 など) を、ファイル名でセリフに [!名前] と書いて鳴らせます (名前は英数字・_・-。内蔵の音は [!chime]・[!click]・[!pop])");
            app.SettingFields.bgmLoop.Text = tr("つなぎ目はクロスフェード。オフなら曲が終わった後は BGM なし");
            app.SettingFields.bgmFile.Tooltip = tr("使ってよい曲だけを選んでください (フリー素材・自分で作った曲など)。MP4 の音声に重ね、Premiere 用 XML では A2 トラックに置きます");
            app.SettingFields.voiceBright.Tooltip = tr("講義の録音・吹き込み・講義の声に似せた音声の、こもった声を明るくします (高い音を持ち上げる)。0 で使わない");
        end

        function onSigning(app)
            % 署名の窓 (SlideCore の slc.signWindow。設定と鍵は AnimatedSlide・RefactoredSlide と共通)
            th = string(app.Cfg.theme); if ~ismember(th, ["light", "dark"]), th = ""; end
            slc.signWindow(App="VoicedSlide", Theme=th);
        end

        function onAddons(app)
            % アドオンの窓 (SlideCore の slc.addonWindow。登録は AnimatedSlide・RefactoredSlide と共通)。
            % VoicedSlide はアドオンの latex/ を tex の組版で使う (slc.compileTex が組版のたびに探すので、読み直しは要らない)
            th = string(app.Cfg.theme); if ~ismember(th, ["light", "dark"]), th = ""; end
            slc.addonWindow(App="VoicedSlide", Theme=th, OnChange=@() app.log(tr("アドオンが変わりました。次の tex の組版から使います。")));
        end

        function onShowAdvanced(app, v)
            app.ShowAdvanced = logical(v);
            app.refreshSettingsVisibility();
        end

        function refreshSettingsVisibility(app)
            % 今の設定に関係する項目だけを出す (音声合成エンジン・音声の元・ポインタのモード)。詳細は切り替えで
            if isempty(app.SettingRows), return; end
            c = app.Cfg; adv = app.ShowAdvanced;
            eng = c.ttsEngine; src = c.voiceSource;
            tts = src ~= "recording" || c.recFallback == "tts";   % 音声合成を使うか
            vis = true(1, numel(app.SettingRows));
            for i = 1:numel(app.SettingRows)
                r = app.SettingRows(i);
                if r.header, continue; end
                if r.level == "adv" && ~adv, vis(i) = false; continue; end
                switch r.name
                    case {"ttsEngine", "rate"},         v = true;
                    case "voice",                       v = tts && ismember(eng, ["windows", "winrt"]);
                    case "cloudOptions",                v = tts && ismember(eng, ["microsoft", "google"]);
                    case "ttsCommand",                  v = tts && eng == "command";
                    case {"sovitsRef", "sovitsVersion", "sovitsFlatten", "sovitsModel", "sovitsGpt", "sovitsRoot"}, v = tts && eng == "sovits";
                    case {"sbv2Model", "sbv2Intonation", "sbv2Length", "sbv2Style", "sbv2StyleWeight", "sbv2Root"}, v = tts && eng == "sbv2";
                    case {"kokoroVoice", "kokoroRoot"}, v = tts && eng == "kokoro";
                    case "ojtVoice",                    v = tts && eng == "pyopenjtalk";
                    case {"micName", "trainText"},      v = true;       % マイクのテスト・学習用の声は音声の元に関係なく使う
                    case "takeFallback",                v = src == "takes" || adv;
                    case {"recMaxSec", "recFallback", "recReview", "recVideo", "recDraft", "recVideoOnly", "recVideoMinScore", "recEmbed", "embedModel"}, v = src == "recording" || adv;
                    case "pointerFile",                 v = c.pointerMode == "manual";
                    case {"pointerShape", "pointerColor", "pointerOutput", "pointerHold", "pointerSize", "useOcr"}, v = c.pointerMode ~= "off" || adv;
                    case {"whisperModelSize", "whisperPython"}, v = ismember(c.asrEngine, ["auto", "matlab"]);
                    case {"whisperCpp", "whisperModel", "whisperVad"}, v = ismember(c.asrEngine, ["auto", "whispercpp"]);
                    case "asrCommand",                  v = c.asrEngine == "command";
                    case {"synthBadgeModel", "synthBadgeText"}, v = c.synthBadge ~= "off";
                    case "sfxLevel",                    v = true;       % セリフの [!名前] の音にも使う
                    case {"bgmLevel", "bgmDuck", "bgmFade", "bgmLoop"}, v = strlength(c.bgmFile) > 0 || adv;
                    otherwise,                          v = true;
                end
                vis(i) = v;
            end
            % 見出しは、その下に出る項目があるときだけ
            hdr = find([app.SettingRows.header]);
            for k = 1:numel(hdr)
                last = numel(app.SettingRows); if k < numel(hdr), last = hdr(k + 1) - 1; end
                vis(hdr(k)) = any(vis(hdr(k) + 1:last));
            end
            for i = 1:numel(app.SettingRows)
                r = app.SettingRows(i);
                app.SettingsGrid.RowHeight{r.row} = ternary(vis(i), ternary(r.header, 30, 24), 0);
                r.label.Visible = vis(i);
                if ~isempty(r.ctrl), r.ctrl.Visible = vis(i); end
            end
        end

        function buildDictTab(app, tab)
            g = uigridlayout(tab, [3 1], RowHeight={"fit", "1x", 26}, Padding=[8 8 8 8]);
            uilabel(g, Tag="muted", WordWrap="on", Text=tr("読み間違える語の読みを登録します (例: AI → エーアイ)。読み上げだけに使い、字幕には元の表記が出ます。言語は ja / en (空欄は ja)。"));
            app.DictTable = uitable(g, ColumnName={tr("表記 (from)"), tr("読み (to)"), tr("言語 (ja / en)")}, ...
                ColumnEditable=true, RowName={}, ...
                CellEditCallback=@(src, ~) app.onDictEdit(src));
            row = uigridlayout(g, [1 6], ColumnWidth={80, 80, 100, 100, 100, "1x"}, Padding=0);
            uibutton(row, Text=tr("行を追加"), ButtonPushedFcn=@(~, ~) app.guard(@() app.onDictAdd()));
            uibutton(row, Text=tr("行を削除"), ButtonPushedFcn=@(~, ~) app.guard(@() app.onDictDelete()));
            uibutton(row, Text=tr("辞書を読込…"), ButtonPushedFcn=@(~, ~) app.guard(@() app.onDictLoad()));
            uibutton(row, Text=tr("辞書を保存"), ButtonPushedFcn=@(~, ~) app.guard(@() app.onDictSave(false)));
            uibutton(row, Text=tr("名前を付けて…"), ButtonPushedFcn=@(~, ~) app.guard(@() app.onDictSave(true)));
        end

        function b = button(app, parent, text, fcn, r, c)
            b = uibutton(parent, Text=text, ButtonPushedFcn=@(~, ~) app.guard(fcn));
            b.Layout.Row = r; b.Layout.Column = c;
        end

        function guard(app, fcn)
            % ボタンの処理を実行し、エラーはログと画面に出す (コールバックのエラーは、そのままでは
            % コマンドウィンドウにしか出ず、アプリでは「何も起きない」ように見えるため)
            try
                fcn();
            catch e
                app.log(tr("エラー: ") + e.message);
                fprintf(2, tr("VoicedSlide のエラー: %s\n"), getReport(e, "extended", "hyperlinks", "off"));
                if isvalid(app.Fig), uialert(app.Fig, e.message, tr("エラー")); end
            end
        end

    end

    %% ===== 表示の更新 =====
    methods (Access = private)
        function refreshAll(app)
            src = app.Cfg.pdfFile;
            if strlength(app.Cfg.texFile) > 0, src = app.Cfg.texFile; elseif strlength(app.Cfg.pptxFile) > 0, src = app.Cfg.pptxFile; end
            setPathLabel(app.PdfLabel, src, "");
            setPathLabel(app.OutLabel, app.Cfg.outDir, "");
            app.refreshScriptLabel();
            app.refreshSettingsVisibility();
            for name = setdiff(string(fieldnames(app.SettingFields)), "voice")'
                h = app.SettingFields.(name);
                v = app.Cfg.(name);
                if isa(h, "matlab.ui.control.CheckBox"), v = logical(v); end
                if isa(h, "matlab.ui.control.DropDown") && ~isempty(h.ItemsData) && ~ismember(v, h.ItemsData)
                    continue                             % 使える選択肢がない (applyAvailability が「使えません」にした)
                end
                h.Value = v;
            end
            app.refreshVoices();
            app.DictTable.Data = app.D;
            app.refreshList();
            app.refreshSlide();
            app.updateEnables();
        end

        function refreshVoices(app)
            % 音声の一覧を、選んでいるエンジンの音声 (性別付き) にする
            h = app.SettingFields.voice;
            engine = app.Cfg.ttsEngine;
            if engine == "sbv2"
                h.Items = {char(tr("(Style-Bert-VITS2: 設定の「Style-Bert-VITS2 のモデル」で指定)"))};
                h.ItemsData = {''};
                h.Enable = "off";
                return
            elseif engine == "sovits"
                h.Items = {char(tr("(講義の声に似せる: 設定の「参照音声 (声を似せる元)」で指定)"))};
                h.ItemsData = {''};
                h.Enable = "off";
                return
            elseif engine == "command"
                h.Items = {char(tr("(外部コマンドの音声はコマンドの中で指定)"))};
                h.ItemsData = {''};
                h.Enable = "off";
                return
            elseif ~ismember(engine, ["windows", "winrt"])
                h.Items = {char(tr("(クラウドの音声は「クラウドのオプション」で指定)"))};
                h.ItemsData = {''};
                h.Enable = "off";
                return
            end
            h.Enable = "on";
            V = slc.listVoices(engine);
            inLang = startsWith(V.language, app.Cfg.audioLang);   % 音声の言語の声だけを並べる
            if any(inLang), V = V(inLang, :); end
            names = V.name;
            labels = V.name + " (" + V.gender + ", " + V.language + ")";
            labels(V.gender == "") = V.name(V.gender == "");
            if ~ismember(app.Cfg.voice, names)
                if isempty(names)
                    names = app.Cfg.voice; labels = app.Cfg.voice + tr(" (見つかりません)");
                elseif any(arrayfun(@(n) startsWith(app.Cfg.voice, n), names))
                    % "Microsoft Haruka Desktop" (System.Speech) → "Microsoft Haruka" (WinRT)
                    app.Cfg.voice = names(find(arrayfun(@(n) startsWith(app.Cfg.voice, n), names), 1));
                elseif any(startsWith(names, app.Cfg.voice))
                    % "Microsoft Haruka" (WinRT) → "Microsoft Haruka Desktop" (System.Speech)
                    app.Cfg.voice = names(find(startsWith(names, app.Cfg.voice), 1));
                else
                    app.Cfg.voice = names(1);            % 日本語の音声が先頭
                end
            end
            h.Items = cellstr(labels);
            h.ItemsData = cellstr(names);
            h.Value = char(app.Cfg.voice);
        end

        function refreshScriptLabel(app)
            L = app.ScriptLabel;
            if app.ScriptSource == "pdf"
                src = ternary(strlength(app.Cfg.texFile) > 0, app.Cfg.texFile, app.Cfg.pdfFile);
                L.Text = tr("TeX の \narration (表示だけ)"); L.Tooltip = tr("PDF に埋め込まれたセリフ: ") + src + tr("。TeX を直して［再読込］");
            elseif app.ScriptSource == "pptx"
                L.Text = tr("PowerPoint のノート (表示だけ)"); L.Tooltip = tr("元: ") + app.Cfg.pptxFile + tr("。ノートを直して保存し［再読込］");
            elseif app.ScriptSource == "recording"
                L.Text = tr("録音の区間の文"); L.Tooltip = tr("区間の表: ") + app.Cfg.segmentFile + tr("。表を直して［区間の表を読み込む］");
            elseif strlength(app.Cfg.scriptFile) == 0
                L.Text = ternary(height(app.S) > 0, tr("(まだ保存していません)"), tr("(未設定)")); L.Tooltip = "";
            else
                setPathLabel(L, app.Cfg.scriptFile, "");
                if app.Dirty, L.Text = L.Text + tr("  ● 未保存"); end
            end
            app.refreshEditable();
            app.updateEnables();
        end

        function tf = slideEditable(app)
            % 表示中のスライドのセリフを編集できるか。tex・PowerPoint・録音の区間から読み込んだセリフは表示だけ
            % (元のファイルと食い違わないように)。録音から整理したときも、区間のないスライドは編集できる
            tf = height(app.S) > 0 && ~ismember(app.ScriptSource, ["pdf", "pptx"]) && ~app.slideHasSegment(app.Sel);
        end

        function refreshEditable(app)
            editable = ternary(app.slideEditable(), "on", "off");
            app.TextArea.Editable = editable;
            app.RateField.Editable = editable; app.PadBeforeField.Editable = editable; app.PadAfterField.Editable = editable;
        end

        function tf = scriptIsReadOnly(app)
            % tex (PDF 埋め込み)・PowerPoint のノートのセリフなら、変更する操作を止めてログに理由を出す
            tf = ismember(app.ScriptSource, ["pdf", "pptx"]) || ...
                (app.ScriptSource == "recording" && all(app.SegSlides));   % 録音: 区間のないスライドは変えられる
            if ~tf, return; end
            if app.ScriptSource == "pdf"
                app.log(tr("セリフは TeX から PDF に埋め込まれたものです。TeX を直して「再読込」してください。"));
            elseif app.ScriptSource == "pptx"
                app.log(tr("セリフは PowerPoint のノートから読み込んだものです。ノートを直して保存し、「再読込」してください。"));
            elseif tf
                app.log(tr("セリフは録音の区間の文です。区間の表 (CSV) を直して「区間の表を読み込む」か、設定の「音声の元」を音声合成に戻してください。"));
            end
        end

        function refreshList(app)
            n = height(app.S);
            dur = repmat({''}, n, 1);
            if ~isempty(app.Clips) && numel(app.Clips) == n
                dur = cellstr(compose("%.1f", [app.Clips.dur]' / app.Cfg.fps));
            end
            t = app.S.(slc.langVar(app.Cfg.audioLang)) + "";        % 音声の言語のセリフを表示
            head = extractBefore(t, min(strlength(t), 30) + 1);
            if app.Cfg.voiceSource == "takes"           % 吹き込んだスライドに印を付ける
                for i = 1:n
                    if isfile(vs.takeFile(app.Cfg, i).wav), head(i) = "●" + head(i); end
                end
            end
            app.SlideTable.Data = [num2cell(app.S.slide), dur, cellstr(head)];
            if n > 0, app.SlideTable.Selection = min(app.Sel, n); end
        end

        function refreshSlide(app)
            n = height(app.S);
            cla(app.Axes);
            if n == 0
                app.SlideLabel.Text = tr("スライドがありません");
                app.TextArea.Value = "";
                return
            end
            k = app.Sel;
            app.SlideLabel.Text = sprintf(tr("スライド %d / %d"), k, n);
            if app.slideHasSegment(k), app.SlideLabel.Text = app.SlideLabel.Text + tr(" (録音の区間)"); end
            app.TextArea.Value = app.S.(slc.langVar(app.EditLang))(k);
            app.refreshEditable();
            if k <= numel(app.Imgs) && isfile(app.Imgs(k))
                im = imshow(imread(app.Imgs(k)), Parent=app.Axes);
                im.ButtonDownFcn = @(~, e) app.onImageClick(e);
                im.ContextMenu = app.Axes.ContextMenu;
            end
            fields = {app.RateField, app.PadBeforeField, app.PadAfterField};
            vars = ["rate", "padBefore", "padAfter"];
            for i = 1:3
                v = app.S.(vars(i))(k);
                if isnan(v), fields{i}.Value = []; else, fields{i}.Value = v; end
            end
        end

        function select(app, k)
            if height(app.S) == 0, return; end
            if ~isempty(app.Recorder), app.stopRecording(); end   % 録音中なら止めて保存してから移る
            app.meterShow(false);                                % マイクのテストの結果の表示を閉じる
            app.commitText();
            app.Sel = max(1, min(k, height(app.S)));
            app.SlideTable.Selection = app.Sel;
            app.refreshSlide();
            app.updateEnables();                         % 前・次
        end

        function cb = contentBox(app, k)
            % スライド k の画像の中で、スライドが占める範囲
            if k <= size(app.PageSize, 1)
                cb = slc.contentBox(app.PageSize(k, 1), app.PageSize(k, 2), app.Cfg.width, app.Cfg.height);
            else
                cb = [0 0 app.Cfg.width app.Cfg.height];
            end
        end

        function log(app, msg)
            line = string(datetime("now", Format="HH:mm:ss")) + "  " + string(msg);
            old = app.Log.Value;
            if isequal(old, {''}), old = {}; end
            app.Log.Value = [old; cellstr(splitlines(line))];
            if app.Ready                                % 起動中は描画を待たない (1 行ごとだと遅い)
                scroll(app.Log, "bottom");
                drawnow limitrate
            end
        end
    end

    %% ===== コールバック =====
    methods (Access = private)
        function onSelectSlide(app, e)
            if ~isempty(e.Selection), app.select(e.Selection(1)); end
        end

        function onImageClick(app, e)
            % クリック位置をスライド上の比率に直し、[*x,y] をクリップボードにコピーする
            cb = app.contentBox(app.Sel);
            p = e.IntersectionPoint;
            u = (p(1) - 0.5 - cb(1)) / cb(3);
            v = (p(2) - 0.5 - cb(2)) / cb(4);
            if e.Button ~= 1, return; end                % 右クリックはメニュー (印を消す)
            if u < 0 || u > 1 || v < 0 || v > 1          % スライドの外 (余白): 印を消す
                app.clearMarks(); return
            end
            if ~isempty(app.Recorder)                    % アフレコ中: その時刻にポインタで指す
                t = app.Recorder.CurrentSample / app.Recorder.SampleRate;
                app.RecClicks(end+1, :) = [t u v];
                app.ClickLabel.Text = sprintf(tr("%.1f 秒にポインタ (%.2f, %.2f)"), t, u, v);
                app.drawMarks(app.RecClicks(:, 2:3), "n");   % 番号付きで描く
                return
            end
            tag = sprintf("[*%.2f,%.2f]", u, v);
            clipboard("copy", char(tag));
            app.ClickLabel.Text = tag + tr(" をコピーしました。セリフの指したい位置に貼り付けてください");
            app.drawMarks([u v], "");
        end

        function clearMarks(app)
            % スライドの上の印 (クリックした位置・ポインタ確認の円) を消す。録音中のクリックの印は残す
            if ~isempty(app.Recorder), return; end
            delete(findobj(app.Axes, Tag="mark"));
        end

        function onKey(app, e)
            if e.Key == "escape", app.clearMarks(); end
        end

        function commitText(app)
            if ~app.slideEditable(), return; end
            t = strtrim(join(string(app.TextArea.Value), " "));
            v = slc.langVar(app.EditLang);
            if t ~= app.S.(v)(app.Sel)
                app.S.(v)(app.Sel) = t;
                app.markDirty();
            end
        end

        function onEditLang(app, lang)
            % 編集するセリフの言語を切り替える (今の編集内容は先に確定する)
            app.commitText();
            app.EditLang = string(lang);
            app.refreshSlide();
        end

        function onSlideParam(app, var, v)
            if height(app.S) == 0 || app.scriptIsReadOnly(), return; end
            if isempty(v), v = NaN; end
            app.S.(var)(app.Sel) = v;
            app.markDirty();
        end

        function markDirty(app)
            app.Dirty = true;
            app.refreshScriptLabel();
            app.refreshList();
        end

        function onSetting(app, name, v)
            if isstring(app.Cfg.(name)) || ischar(app.Cfg.(name)), v = string(v); end
            app.Cfg.(name) = v;
            c = onCleanup(@() app.updateEnables());      % ポインタのモード・音声の元・参考セリフなど
            if ismember(name, ["ttsEngine", "voiceSource", "pointerMode", "asrEngine", "synthBadge", "recFallback", "sfxTransition", "sfxPointer", "bgmFile"])
                app.refreshSettingsVisibility();         % 関係する項目だけを出す
            end
            if ismember(name, ["pdftotext", "useOcr", "width", "height"]), app.Ctx = []; end
            if name == "sfxDir"                          % 使える名前を知らせる (セリフに [!名前] と書く)
                app.log(tr("使える効果音: ") + strjoin("[!" + slc.soundNames(v) + "]", " "));
            end
            if name == "uiLang", app.onUiLang(v); end   % ヘッダーの欄と同じ
            if name == "theme"
                theme(app.Fig, v);
                if ~isempty(app.HelpFig) && isvalid(app.HelpFig), theme(app.HelpFig, v); end
                app.applyTheme();
            end
            if name == "localOnly" && ~isempty(app.Env)
                app.applyAvailability();                 % 外に送る選択肢を外す / 戻す
                app.log(ternary(v, tr("ローカルだけで処理します (OpenAI・クラウドの音声合成・外部の生成 AI への依頼文を使いません)。"), ...
                    tr("外部のサービスも選べるようにしました。")));
            end
            if ismember(name, ["ttsEngine", "audioLang"])
                app.refreshVoices();
                app.log(tr("音声: ") + app.SettingFields.voice.Items{app.SettingFields.voice.ValueIndex});
            end
            if name == "audioLang"
                app.Clips = [];
                app.refreshList();
            end
            if name == "voiceSource"
                app.Clips = [];
                if v == "recording" && (strlength(app.Cfg.segmentFile) == 0 || ~isfile(app.Cfg.segmentFile))
                    app.log(tr("注意: 録音の区間の表がありません。「自動生成」タブの「録音から整理」で作ってください。"));
                elseif v ~= "recording" && app.ScriptSource == "recording"
                    app.ScriptSource = "file";           % 録音の整理をやめたら、セリフを編集できるようにする
                    app.markDirty();
                    app.log(tr("録音の区間の文をセリフとして編集できるようにしました。"));
                end
                if v == "takes"
                    app.log(tr("自分の声で吹き込む: スライドを選んで「● 録音」で吹き込みます。録音中にスライドをクリックすると、その時刻にポインタが指します。"));
                end
                app.refreshScriptLabel();
                app.refreshList();                       % 吹き込んだスライドの印 (●)
            end
        end

        function onChooseRecordings(app, kind)
            % 録音と文字起こしのフォルダ・ファイルを「録音」の欄に足す (; で区切る)
            if kind == "folder"
                p = uigetdir(pwd, tr("録音と文字起こしのフォルダを選択"));
                figure(app.Fig);
                if isequal(p, 0), return; end
                add = string(p);
            else
                [f, p] = uigetfile({"*.m4a;*.mp4;*.wav;*.mp3;*.mov;*.vtt;*.srt;*.json", ...
                    tr("録音と文字起こし (*.m4a, *.mp4, *.wav, *.mp3, *.vtt, *.srt, *.json)")}, ...
                    tr("録音と文字起こしを選択 (両方を選ぶ)"), MultiSelect="on");
                figure(app.Fig);
                if isequal(f, 0), return; end
                add = string(fullfile(p, f));
            end
            cur = strtrim(split(app.Cfg.recordings, ";"));
            cur = unique([cur(strlength(cur) > 0); add(:)], "stable");
            app.Cfg.recordings = join(cur, ";");
            app.SettingFields.recordings.Value = app.Cfg.recordings;
            app.updateEnables();
        end

        function onChooseSettingFile(app, name, filter)
            % 始めの場所: 今の値のフォルダ。学習した声のモデルは Style-Bert-VITS2 の model_assets
            % (~/.local の下は隠しフォルダで、Linux の選ぶ窓からはたどれない)
            start = "";
            if strlength(app.Cfg.(name)) > 0, start = fileparts(app.Cfg.(name)); end
            if name == "sbv2Model" && ~isfolder(start)
                root = slc.findSbv2(app.Cfg);
                if strlength(root) > 0, start = fullfile(root, "model_assets"); end
            end
            if isfolder(start)
                [f, p] = uigetfile(filter, tr("ファイルを選択"), char(fullfile(start, filesep)));
            else
                [f, p] = uigetfile(filter, tr("ファイルを選択"));
            end
            figure(app.Fig);
            if isequal(f, 0), return; end
            app.Cfg.(name) = string(fullfile(p, f));
            app.SettingFields.(name).Value = app.Cfg.(name);
            if name == "bgmFile", app.refreshSettingsVisibility(); end   % BGM の大きさなどを出す
            app.updateEnables();
        end

        function onChooseSettingFolder(app, name)
            p = uigetdir(pwd, tr("フォルダを選択"));
            figure(app.Fig);
            if isequal(p, 0), return; end
            app.onSetting(name, string(p));
            app.SettingFields.(name).Value = app.Cfg.(name);
        end

        function onChooseRefFolder(app)
            p = uigetdir(pwd, tr("参考セリフのフォルダを選択"));
            figure(app.Fig);
            if isequal(p, 0), return; end
            app.Cfg.refFile = string(p);
            app.SettingFields.refFile.Value = app.Cfg.refFile;
            app.updateEnables();
        end

        function onChoosePdf(app)
            [f, p] = uigetfile({"*.pdf;*.tex;*.pptx", tr("スライド (*.pdf, *.tex, *.pptx)")}, tr("スライドの PDF・TeX・PowerPoint を選択"));
            figure(app.Fig);
            if isequal(f, 0), return; end
            file = string(fullfile(p, f));
            [~, ~, ext] = fileparts(file);
            app.Cfg.texFile = ""; app.Cfg.pptxFile = "";
            if lower(ext) == ".tex"
                app.Cfg.texFile = file;
                app.runStep(@app.doRecompile);          % 組版してから PDF を開く
            elseif lower(ext) == ".pptx"
                app.Cfg.pptxFile = file;
                app.runStep(@app.doRecompile);          % PDF に書き出してから開く (セリフはノート)
            else
                app.log(tr("PDF を読み込んでいます: ") + file);
                app.runStep(@(dlg) app.openPdfStep(file, dlg));   % 処理中を表示し、エラーは画面とログに出す
            end
        end

        function openPdfStep(app, file, dlg)
            dlg.Indeterminate = "on";
            dlg.Message = tr("PDF を読み込んでいます…");
            app.setPdf(file);
        end

        function doRecompile(app, dlg)
            % tex を latexmk で組版し (pptx なら PDF に書き出し)、できた PDF とセリフを読み直す。スライド画像も作り直す
            if strlength(app.Cfg.pptxFile) > 0
                app.doReloadPptx(dlg);
                return
            end
            if strlength(app.Cfg.texFile) == 0
                app.log(tr("TeX・pptx が選ばれていません (「PDF…」で .tex か .pptx を選んでください)。"));
                return
            end
            dlg.Indeterminate = "on";
            dlg.Message = tr("TeX を組版しています (latexmk)…");
            app.log(dlg.Message);
            pdf = slc.compileTex(app.Cfg.texFile);
            app.setPdf(pdf);
            app.doImages(dlg);                          % ページが変わっているかもしれないので作り直す
        end

        function doReloadPptx(app, dlg)
            % PowerPoint のノートを読み、PowerPoint で PDF に書き出して開く (アニメーションの段階を分ける)
            dlg.Indeterminate = "on";
            dlg.Message = tr("PowerPoint のノートを読んでいます…");
            app.log(dlg.Message);
            [~, info] = slc.readPptxNotes(app.Cfg.pptxFile);
            [p, name] = fileparts(app.Cfg.pptxFile);
            pdf = string(fullfile(p, name + ".pdf"));
            try
                dlg.Message = tr("PowerPoint で PDF に書き出しています…");
                app.log(dlg.Message);
                pdf = slc.pptxToPdf(app.Cfg.pptxFile, pdf, info.anim);
            catch e
                if ~isfile(pdf), rethrow(e); end
                app.log(tr("注意: ") + e.message);
                app.log(tr("同じ名前の PDF を使います: ") + pdf);
                if any([info.anim.expand])
                    app.log(tr("注意: アニメーションの段階 (@click) は、PowerPoint で書き出したときだけページに分かれます。"));
                end
            end
            app.setPdf(pdf);
            app.applyPptxNotes();
            app.doImages(dlg);                          % ページが変わっているかもしれないので作り直す
        end

        function applyPptxNotes(app)
            % PowerPoint のノートをセリフにする (表示だけ)。ページ数が PDF と違えば知らせる
            [N, info] = slc.readPptxNotes(app.Cfg.pptxFile);
            n = pdfinfo(app.Cfg.pdfFile).NumPages;
            if height(N) ~= n
                app.log(sprintf(tr("注意: ノートから %d ページ分のセリフを読みましたが、PDF は %d ページです。PowerPoint で書き出し直してください。"), height(N), n));
            end
            app.S = resizeScript(N, n);
            app.ScriptSource = "pptx";
            app.Dirty = false;
            app.log(sprintf(tr("PowerPoint のノートを読み込みました (スライド %d 枚、非表示 %d 枚、ページ %d、日本語 %d・英語 %d)。"), ...
                info.nSlides, numel(info.hidden), height(N), sum(strlength(N.text) > 0), sum(strlength(N.textEn) > 0)));
            app.refreshAll();
        end

        function setPdf(app, pdf)
            % PDF を設定し、出力先とセリフの既定パスを決め、既存の画像とセリフを読み込む
            % PDF にセリフが添付されていれば (tex の \narration)、それを読み込んで表示だけにする
            [p, name] = fileparts(pdf);
            pj = fullfile(p, name + "_project.json");
            savedOut = false;
            if isfile(pj) && string(app.Cfg.pdfFile) ~= string(pdf)
                % 別の PDF (tex・pptx) を開いた: 同じ名前のプロジェクトがあれば設定を読む (1.6.1。AnimatedSlide と同じ。
                % 前は読まず、英語版のチュートリアルの設定 (Kokoro・English) が効かなかった)。組版し直し・
                % ［プロジェクトを開く…］は同じ PDF なので読まない (画面で変えた設定を戻さない)
                saved = jsondecode(slc.readText(pj));
                savedOut = isfield(saved, "outDir") && strlength(string(saved.outDir)) > 0;
                keep = struct(texFile=app.Cfg.texFile, pptxFile=app.Cfg.pptxFile);
                cfg = vs.loadProject(pj);
                cfg.uiLang = slc.uiLang();                % 画面の言語はプロジェクトではなく、この PC の設定
                cfg.texFile = keep.texFile; cfg.pptxFile = keep.pptxFile;
                app.Cfg = cfg;
                if ~isempty(app.Env), app.applyAvailability(); end   % この PC で使えない設定を切り替える
                app.D = slc.readDict(app.Cfg.dictFile);
                app.log(tr("プロジェクトを読みました: ") + pj);
            end
            app.Cfg.pdfFile = pdf;
            if ~savedOut, app.Cfg.outDir = string(fullfile(p, name + "_out")); end
            if strlength(app.Cfg.scriptFile) == 0
                md = string(fullfile(p, name + "_script.md"));
                csv = string(fullfile(p, name + "_script.csv"));
                if ~isfile(md) && isfile(csv), app.Cfg.scriptFile = csv; else, app.Cfg.scriptFile = md; end
            end
            app.Clips = [];
            app.Ctx = [];
            info = pdfinfo(pdf);
            nPages = info.NumPages;
            app.PageSize = info.PageSize(:, 3:4) - info.PageSize(:, 1:2);
            imgs = string(fullfile(app.Cfg.outDir, "slides", compose("slide%02d.png", (1:nPages)')));
            if all(isfile(imgs))
                app.Imgs = imgs;
                app.log(sprintf(tr("既存のスライド画像 %d 枚を読み込みました。"), nPages));
            else
                app.Imgs = strings(0, 1);
                app.log(sprintf(tr("PDF: %d ページ。「画像化」を押してください。"), nPages));
            end
            [S, A, found] = slc.readPdfNarration(pdf, nPages, slc.popplerTool(app.Cfg, "pdfdetach"));
            if found
                app.S = S;
                app.ScriptSource = "pdf";
                app.Dirty = false;
                app.log(sprintf(tr("PDF に埋め込まれたセリフを読み込みました (日本語 %d 枚・英語 %d 枚、\\pointhere %d 個)。"), ...
                    sum(strlength(S.text) > 0), sum(strlength(S.textEn) > 0), height(A)));
            else
                app.ScriptSource = "file";
                if isfile(app.Cfg.scriptFile)
                    app.loadScript(app.Cfg.scriptFile, nPages);
                else
                    app.S = resizeScript(app.S, nPages);
                end
            end
            % セリフが片方の言語にしか無ければ、その言語を編集する (英語だけの台本・TeX を開くと空の欄が出ていた。1.6.1)
            hasJa = any(strlength(app.S.text) > 0); hasEn = any(strlength(app.S.textEn) > 0);
            if hasJa ~= hasEn
                app.EditLang = ternary(hasEn, "en", "ja");
                h = findobj(app.Fig, Tag="editLang"); if ~isempty(h), h.Value = app.EditLang; end
            end
            app.Sel = 1;
            app.refreshAll();
        end

        function onLoadScript(app)
            [f, p] = uigetfile({"*.md;*.txt;*.csv", tr("セリフ (*.md, *.txt, *.csv)")}, tr("セリフを選択"));
            figure(app.Fig);
            if isequal(f, 0), return; end
            app.Cfg.scriptFile = string(fullfile(p, f));
            n = max(numel(app.Imgs), height(app.S));
            if strlength(app.Cfg.pdfFile) > 0, n = pdfinfo(app.Cfg.pdfFile).NumPages; end
            app.loadScript(app.Cfg.scriptFile, n);
            if app.ScriptSource == "pdf"                % 明示的に読み込んだファイルを優先する
                app.log(tr("PDF に埋め込まれたセリフの代わりに、このファイルのセリフを使います。"));
                app.ScriptSource = "file";
            end
            app.refreshAll();
        end

        function loadScript(app, f, nSlides)
            T = slc.readScript(f);
            if nSlides == 0, nSlides = height(T); end
            extra = T.text(nSlides+1:end);
            if any(strlength(extra) > 0)
                app.log(sprintf(tr("警告: セリフはスライド %d まであります。PDF は %d ページなので、超えた分は使いません。"), ...
                    height(T), nSlides));
            end
            app.S = resizeScript(T, nSlides);
            nEmpty = sum(strlength(app.S.text) == 0);
            if nEmpty > 0
                app.log(sprintf(tr("セリフが空のスライドが %d 枚あります (無音で %g 秒表示)。"), nEmpty, app.Cfg.silentDur));
            end
            app.Dirty = false;
            app.Clips = [];
            app.log(tr("セリフを読み込みました: ") + f);
        end

        function ok = onSaveScript(app, saveAs)
            ok = false;
            app.commitText();
            f = app.Cfg.scriptFile;
            if saveAs || strlength(f) == 0
                [fn, p] = uiputfile({"*.md", tr("Markdown 形式 (*.md)"); "*.csv", tr("CSV 形式 (*.csv)")}, ...
                    tr("セリフを保存"), f);
                figure(app.Fig);
                if isequal(fn, 0), return; end
                f = string(fullfile(p, fn));
            end
            vs.writeScript(f, app.S);
            app.Cfg.scriptFile = f;
            app.Dirty = false;
            app.refreshAll();
            app.log(tr("セリフを保存しました: ") + f);
            ok = true;
        end

        function onChooseOut(app)
            p = uigetdir(app.Cfg.outDir, tr("出力先フォルダを選択"));
            figure(app.Fig);
            if isequal(p, 0), return; end
            app.Cfg.outDir = string(p);
            app.Ctx = [];
            app.refreshAll();
        end

        function onOpenProject(app)
            [f, p] = uigetfile("*.json", tr("プロジェクトを開く"));
            figure(app.Fig);
            if isequal(f, 0), return; end
            app.openProjectFile(fullfile(p, f));
        end

        function openProjectFile(app, file)
            % プロジェクト (.json) の設定・PDF・セリフ・出力先を読み込む (［プロジェクトを開く…］と、言語を変えて開き直すとき)
            cfg = vs.loadProject(file);
            cfg.uiLang = slc.uiLang();                    % 画面の言語はプロジェクトではなく、この PC の設定
            app.Cfg = cfg;
            if ~isempty(app.Env), app.applyAvailability(); end   % この PC で使えない設定を切り替える
            app.D = slc.readDict(cfg.dictFile);
            app.S = slc.emptyScript(0);
            if strlength(cfg.pdfFile) > 0 && isfile(cfg.pdfFile)
                outDir = cfg.outDir;
                app.setPdf(cfg.pdfFile);
                app.Cfg.outDir = outDir;           % 保存されていた出力先を優先
                if strlength(cfg.pptxFile) > 0 && isfile(cfg.pptxFile), app.applyPptxNotes(); end
                if cfg.voiceSource == "recording" && isfile(cfg.segmentFile)   % 録音の区間の文をセリフに
                    app.applySegments(vs.segmentText(vs.readSegments(cfg.segmentFile), height(app.S)), cfg.segmentFile);
                end
            end
            app.refreshAll();
            app.log(tr("プロジェクトを開きました: ") + file);
        end

        function onUiLang(app, v)
            % 画面の言語を選んだ: この PC の設定に保存し、［開き直す］を押せるようにする (ヘッダーの欄と設定の欄をそろえる)
            v = string(v);
            setpref("VoicedSlide", "uiLang", v);
            app.Cfg.uiLang = v;
            if app.LangDrop.Value ~= v, app.LangDrop.Value = v; end
            f = app.SettingFields.uiLang; if f.Value ~= v, f.Value = v; end
            pending = v ~= slc.uiLang();
            app.updateEnables();                          % ［↻ 開き直す］を押せるようにする (録音中は押せない)
            th = slc.uiTheme(app.Fig.Theme.BaseColorStyle);
            if pending
                app.Btn.restart.BackgroundColor = th.fill; app.Btn.restart.FontColor = th.onPrimary;
                app.log(ternary(v == "en", "Display language: English. Press [↻ Restart] (top right) to reopen VoicedSlide in English.", ...
                    "画面の言語: 日本語。右上の［↻ 開き直す］を押すと、日本語で開き直します。"));
            else
                app.Btn.restart.BackgroundColor = app.Btn.openProject.BackgroundColor; app.Btn.restart.FontColor = app.Btn.openProject.FontColor;
            end
        end

        function restartApp(app)
            % 選んだ言語で開き直す。今の状態 (設定・PDF・出力先) を仮のプロジェクトに書き、新しいアプリで読み込む
            app.commitText();
            if app.Dirty
                a = uiconfirm(app.Fig, tr("セリフに未保存の変更があります。保存しますか？"), tr("↻ 開き直す"), ...
                    Options=[tr("保存する"), tr("保存しない"), tr("キャンセル")], DefaultOption=1, CancelOption=3);
                if a == tr("キャンセル"), return; end
                if a == tr("保存する") && ~app.onSaveScript(false), return; end
            end
            tmp = string(tempname) + "_voicedslide.json";
            slc.saveProject(tmp, app.Cfg);
            c = onCleanup(@() delete(tmp));
            pos = app.Fig.Position;
            app.Fig.Visible = "off";
            VoicedSlideApp(Project=tmp, Position=pos);
            delete(app);
        end

        function onSaveProject(app)
            if app.Dirty && ~app.onSaveScript(false), return; end
            def = "project.json";
            if strlength(app.Cfg.pdfFile) > 0
                [p, name] = fileparts(app.Cfg.pdfFile);
                def = fullfile(p, name + "_project.json");
            end
            [f, p] = uiputfile("*.json", tr("プロジェクトを保存"), def);
            figure(app.Fig);
            if isequal(f, 0), return; end
            slc.saveProject(fullfile(p, f), app.Cfg);
            app.log(tr("プロジェクトを保存しました: ") + fullfile(p, f));
        end

        function onDictEdit(app, src)
            app.D = src.Data;
        end

        function onDictAdd(app)
            app.D(end+1, :) = {"", "", app.Cfg.audioLang};
            app.DictTable.Data = app.D;
        end

        function onDictDelete(app)
            sel = app.DictTable.Selection;
            if isempty(sel), return; end
            app.D(unique(sel(:, 1)), :) = [];
            app.DictTable.Data = app.D;
        end

        function onDictLoad(app)
            [f, p] = uigetfile({"*.csv", tr("辞書 CSV (*.csv)")}, tr("読み替え辞書を選択"));
            figure(app.Fig);
            if isequal(f, 0), return; end
            app.Cfg.dictFile = string(fullfile(p, f));
            app.D = slc.readDict(app.Cfg.dictFile);
            app.DictTable.Data = app.D;
            app.log(sprintf(tr("辞書を読み込みました (%d 語): %s"), height(app.D), app.Cfg.dictFile));
        end

        function onDictSave(app, saveAs)
            f = app.Cfg.dictFile;
            if saveAs || strlength(f) == 0
                [fn, p] = uiputfile({"*.csv", tr("辞書 CSV (*.csv)")}, tr("読み替え辞書を保存"), "dict.csv");
                figure(app.Fig);
                if isequal(fn, 0), return; end
                f = string(fullfile(p, fn));
            end
            dict = app.D(app.D.from ~= "", :);
            writetable(dict, f, Encoding="UTF-8", QuoteStrings="minimal");
            app.Cfg.dictFile = f;
            app.log(tr("辞書を保存しました: ") + f);
        end

        function onClose(app)
            app.commitText();
            if app.Dirty
                a = uiconfirm(app.Fig, tr("セリフに未保存の変更があります。保存しますか？"), tr("終了"), ...
                    Options=[tr("保存する"), tr("保存しない"), tr("キャンセル")], DefaultOption=1, CancelOption=3);
                if a == tr("キャンセル"), return; end
                if a == tr("保存する") && ~app.onSaveScript(false), return; end
            end
            delete(app);
        end
    end

    %% ===== 処理 =====
    methods (Access = private)
        function runStep(app, fcn)
            % 進捗ダイアログを出して処理を実行し、エラーはダイアログとログに出す。
            % 処理中にボタンを何度押しても、重ねて始めない (Photoshop の起動待ちなどで押し直されたため)
            if app.Busy
                app.log(tr("処理中です。終わるまでお待ちください。"));
                return
            end
            app.Busy = true;
            busy = onCleanup(@() app.setBusy(false));
            app.commitText();
            dlg = uiprogressdlg(app.Fig, Title=tr("処理中"), Message=tr("準備中…"));
            c = onCleanup(@() close(dlg));
            try
                fcn(dlg);
            catch e
                app.log(tr("エラー: ") + e.message);
                uialert(app.Fig, e.message, tr("エラー"));
            end
            app.updateEnables();                         % 画像化・読み込みなどで状態が変わる
        end

        function setBusy(app, v)
            if isvalid(app), app.Busy = v; end
        end

        function requirePdf(app)
            if strlength(app.Cfg.pdfFile) == 0, error(tr("PDF が選ばれていません。")); end
        end

        function ctx = getCtx(app, dlg)
            % 位置探し用の情報 (PDF の文字・OCR キャッシュ)。作り直しが必要なときだけ作る
            app.requirePdf();
            if isempty(app.Ctx)
                dlg.Message = tr("PDF の文字情報を読み込んでいます…");
                cfg = app.Cfg;
                cfg.pointerMode = "semi";            % 手動の指定ファイルはここでは読まない
                app.Ctx = slc.pointerContext(cfg, app.Imgs);
                for m = app.Ctx.msgs', app.log(tr("注意: ") + m); end
            end
            ctx = app.Ctx;
        end

        function k = targets(app)
            switch app.GenTarget.Value
                case "current", k = app.Sel;
                case "empty",   k = find(strlength(app.S.(slc.langVar(app.GenLang.Value))) == 0)';
                otherwise,      k = 1:height(app.S);
            end
            if app.ScriptSource == "recording"           % 録音の区間のあるスライドは変えない
                k = k(~app.slideHasSegment(k));
            end
        end

        function tf = slideHasSegment(app, k)
            tf = app.ScriptSource == "recording" & k <= numel(app.SegSlides);
            tf(tf) = app.SegSlides(k(tf));
        end

        function doImages(app, dlg)
            app.requirePdf();
            dlg.Indeterminate = "on";
            dlg.Message = tr("PDF を画像に変換しています (") + app.Cfg.converter + ")…";
            app.log(dlg.Message);
            [app.Imgs, msg] = slc.pdfToImages(app.Cfg.pdfFile, fullfile(app.Cfg.outDir, "slides"), app.Cfg);
            if strlength(msg) > 0, app.log(tr("注意: ") + msg); end
            if height(app.S) ~= numel(app.Imgs)
                app.S = resizeScript(app.S, numel(app.Imgs));
            end
            app.Clips = [];
            app.Ctx = [];
            app.log(sprintf(tr("スライド %d 枚を画像化しました。"), numel(app.Imgs)));
            app.refreshAll();
        end

        function ensureImages(app, dlg)
            if isempty(app.Imgs) || ~all(isfile(app.Imgs)), app.doImages(dlg); end
            dlg.Indeterminate = "off";
        end

        function doGenerate(app, dlg)
            if app.scriptIsReadOnly(), return; end
            app.ensureImages(dlg);
            k = app.targets();
            if isempty(k), app.log(tr("対象のスライドがありません。")); return; end
            ctx = app.getCtx(dlg);
            method = app.GenMethod.Value;
            lang = string(app.GenLang.Value);
            dlg.Indeterminate = "off";
            dlg.Message = tr("セリフを作成しています…");
            [app.S, msgs] = vs.generateScript(app.S, ctx, app.Cfg, method, k, ...
                @(i, n) progress(dlg, i, n, tr("セリフ")), lang);
            for m = msgs', app.log(tr("注意: ") + m); end
            app.log(sprintf(tr("%d 枚の%sのセリフを作成しました (%s)。内容を確認して直してください。"), ...
                numel(k), ternary(lang == "en", tr("英語"), tr("日本語")), app.GenMethod.Items{app.GenMethod.ValueIndex}));
            app.Clips = [];
            app.EditLang = lang;                     % 作ったセリフを表示する
            h = findobj(app.Fig, Tag="editLang");
            h.Value = lang;
            app.markDirty();
            app.refreshSlide();
        end

        function doShowReference(app, dlg)
            % 表示中のスライドに関係する参考セリフの段落をログに出す
            if strlength(app.Cfg.refFile) == 0
                app.log(tr("参考セリフが指定されていません (「自動生成」タブの「参考セリフ」)。"));
                return
            end
            app.ensureImages(dlg);
            ctx = app.getCtx(dlg);
            dlg.Indeterminate = "on";
            P = vs.readReference(app.Cfg.refFile, app.Cfg);
            [title, body] = slc.slideText(ctx, app.Sel);
            [ref, idx] = vs.pickReference(P, [title; body(:)], 800);
            if strlength(ref) == 0
                app.log(sprintf(tr("スライド %d に関係する参考は見つかりませんでした (参考は %d 段落)。"), app.Sel, numel(P)));
                return
            end
            app.log(sprintf(tr("スライド %d の参考 (%d 段落中の %s 番目):"), app.Sel, numel(P), join(string(idx'), ", ")));
            for line = splitlines(ref)', app.log("  " + line); end
        end

        function doExportPrompt(app, dlg)
            % 外部の生成 AI に渡す依頼文を .md に書き出し、クリップボードにもコピーする
            app.ensureImages(dlg);
            k = app.targets();
            if isempty(k), app.log(tr("対象のスライドがありません。")); return; end
            [~, base] = fileparts(app.Cfg.pdfFile);
            [f, p] = uiputfile("*.md", tr("依頼文の保存先"), fullfile(app.Cfg.outDir, base + "_prompt.md"));
            figure(app.Fig);
            if isequal(f, 0), return; end
            ctx = app.getCtx(dlg);
            dlg.Indeterminate = "on";
            lang = string(app.GenLang.Value);
            text = vs.exportPrompt(app.S, ctx, app.Cfg, k, lang, string(fullfile(p, f)));
            clipboard("copy", text);
            app.log(sprintf(tr("%d 枚分の依頼文を書き出し、クリップボードにもコピーしました: %s"), numel(k), fullfile(p, f)));
            app.log(tr("  生成 AI に貼り付け (スライドの PDF も添付すると図や数式も読めます)、返事をコピーして「返事を取り込む」を押してください。"));
            app.log(tr("  注意: 外部の AI にはスライドの文字と参考セリフが送られます。所属機関の規程に従ってください。"));
        end

        function doImportNarration(app, dlg)
            % クリップボードにある生成 AI の返事を、セリフが書かれたスライドだけ取り込む
            if app.scriptIsReadOnly(), return; end
            app.ensureImages(dlg);
            lang = string(app.GenLang.Value);
            v = slc.langVar(lang);
            old = app.S;
            [app.S, k] = vs.importNarration(app.S, string(clipboard("paste")), lang);
            seg = app.slideHasSegment(1:height(app.S));   % 録音の区間のあるスライドは変えない
            app.S(seg, :) = old(seg, :); k = k(~seg(k));
            if isempty(k)
                app.log(tr("取り込めるセリフがありませんでした。返事全体をコピーしてから押してください。"));
                return
            end
            ctx = app.getCtx(dlg);
            for i = k                                % 印をスライドの文字と照らし合わせて整える
                [title, body] = slc.slideText(ctx, i);
                app.S.(v)(i) = vs.cleanNarration(app.S.(v)(i), join([title; body(:)], ""), 2000, lang);
            end
            app.log(sprintf(tr("生成 AI の返事から %d 枚の%sのセリフを取り込みました (スライド %s)。内容を確認して直してください。"), ...
                numel(k), ternary(lang == "en", tr("英語"), tr("日本語")), join(string(k), ", ")));
            app.Clips = [];
            app.EditLang = lang;
            h = findobj(app.Fig, Tag="editLang");
            h.Value = lang;
            app.markDirty();
            app.refreshList();
            app.refreshSlide();
        end

        function doTranscribe(app, dlg)
            % 文字起こしのない録音を、PC の中の Whisper で書き起こす (結果は出力先の transcripts に置く)
            paths = strtrim(split(app.Cfg.recordings, ";")); paths = paths(strlength(paths) > 0);
            outDir = fullfile(app.Cfg.outDir, "transcripts");
            [R, ~, missing] = vs.findRecordings(paths, outDir);
            if isempty(missing)
                app.log(sprintf(tr("文字起こしのない録音はありません (%d 本とも組があります)。"), height(R)));
                return
            end
            [wexe, wmodel] = slc.findWhisper(app.Cfg);
            useMatlab = app.Cfg.asrEngine == "matlab" || (app.Cfg.asrEngine == "auto" && (wexe == "" || wmodel == "") && slc.hasMatlabWhisper(app.Cfg));
            if useMatlab && slc.matlabWhisperModel(app.Cfg.whisperModelSize) == ""   % モデルのファイルがまだない
                sz = struct(large="2.9 GB", medium="1.5 GB", small="0.5 GB", base="0.15 GB", tiny="0.08 GB");
                a = uiconfirm(app.Fig, sprintf(tr("MATLAB の Whisper のモデル (%s、%s) を MathWorks からダウンロードします。よろしいですか (音声などは送りません)。"), ...
                    app.Cfg.whisperModelSize, sz.(app.Cfg.whisperModelSize)), tr("モデルのダウンロード"), Options=[tr("ダウンロードする"), tr("やめる")]);
                if a ~= tr("ダウンロードする"), return; end
                dlg.Indeterminate = "on"; dlg.Message = tr("Whisper のモデルをダウンロードしています…");
                app.log(tr("Whisper のモデルを保存しました: ") + slc.matlabWhisperModel(app.Cfg.whisperModelSize, true));
            end
            dlg.Indeterminate = "on";
            for i = 1:numel(missing)
                dlg.Message = sprintf(tr("文字起こし %d / %d (%s)… 録音の長さの数分の 1 から数倍かかります"), i, numel(missing), app.Cfg.asrEngine);
                app.log(dlg.Message + " " + missing(i));
                t0 = tic;
                f = slc.transcribe(missing(i), app.Cfg, outDir);
                app.log(sprintf(tr("文字起こしを保存しました (%.0f 秒): %s"), toc(t0), f));
            end
            app.log(tr("「録音から整理」で、この文字起こしを使います。"));
        end

        function doOrganize(app, dlg)
            % 過去の講義の録音を、今のスライドに沿って整理し直す (区間の表を作り、音声の元を録音にする)
            app.ensureImages(dlg);
            ctx = app.getCtx(dlg);
            dlg.Indeterminate = "on";
            dlg.Message = tr("録音の文字起こしを読み、スライドに割り当てています…");
            app.log(dlg.Message);
            [p, name] = fileparts(app.Cfg.pdfFile);
            file = string(fullfile(p, name + "_segments.csv"));
            [S2, ~, msgs] = vs.organizeRecordings(app.Cfg, ctx, app.S, file);
            for m = msgs', app.log(m); end
            app.applySegments(S2.text, file);
            app.logNoSegment();
            app.log(tr("区間の表: ") + file + tr(" (直したら「区間の表を読み込む」)。「すべて実行」で、録音の声の動画になります。"));
        end

        function doVoiceSamples(app, dlg)
            % 区間の表から、声を似せる音声合成の参照音声の候補を切り出す (出力先の voice フォルダ)
            dlg.Indeterminate = "on";
            dlg.Message = tr("講師の声の見本を切り出しています…");
            out = fullfile(app.Cfg.outDir, "voice");
            list = vs.voiceSamples(app.Cfg.segmentFile, app.Cfg, out, 20);
            app.log(sprintf(tr("声の見本を %d 個切り出しました: %s"), numel(list), out));
            app.log(tr("  学生の声などが入っていないか、必ず聞いて確かめてください。落ち着いた話し方のものを参照音声に選ぶと、抑揚が穏やかになります。"));
            if strlength(app.Cfg.sovitsRef) == 0 || ~isfile(app.Cfg.sovitsRef)
                app.Cfg.sovitsRef = list(1);
                app.SettingFields.sovitsRef.Value = list(1);
                app.log(tr("  参照音声に ") + list(1) + tr(" を設定しました (設定の「参照音声 (声を似せる元)」で変えられます)。"));
            end
        end

        function doRewrite(app, dlg)
            % 各スライドで講師が話した内容を集め、PC の中の LLM で筋の通ったセリフに書き直す (音声は音声合成)
            app.ensureImages(dlg);
            ctx = app.getCtx(dlg);
            dlg.Indeterminate = "on";
            dlg.Message = tr("各スライドで講師が話した内容を集めています…");
            [refs, msgs] = vs.lectureBySlide(app.Cfg, ctx, app.S);
            for m = msgs', app.log(m); end
            dlg.Indeterminate = "off"; dlg.Message = tr("講師の説明を書き直しています…");
            n = height(app.S);
            [S2, gm] = vs.generateScript(app.S, ctx, app.Cfg, "rewrite", 1:n, @(i, m) progress(dlg, i, m, tr("書き直し")), "ja", refs);
            for m = gm', app.log(tr("注意: ") + m); end
            app.S = S2;
            if app.ScriptSource == "recording", app.ScriptSource = "file"; end
            app.SegSlides = false(n, 1);
            app.Cfg.voiceSource = "tts"; app.SettingFields.voiceSource.Value = "tts";
            app.Clips = [];
            app.markDirty();
            app.log(sprintf(tr("講義の内容から %d 枚のセリフを書き直しました (講師の説明がないスライドは、スライドの文字から作りました)。読んで直してから「すべて実行」してください。"), n));
            if app.Cfg.ttsEngine ~= "sovits" && ~isempty(app.Env) && isfield(app.Env.has, "sovits") && app.Env.has.sovits
                app.log(tr("  設定の「音声合成エンジン」を「講義の声に似せる (GPT-SoVITS)」にすると、講師に近い声で読めます。"));
            end
            app.refreshAll();
        end

        function doFillSegments(app, dlg)
            % 今の区間の表は残し、区間のないスライドだけを「録音」の欄の録音で埋めて書き足す
            if strlength(app.Cfg.segmentFile) == 0 || ~isfile(app.Cfg.segmentFile)
                app.log(tr("先に「録音から整理」で区間の表を作ってください。")); return
            end
            app.ensureImages(dlg);
            ctx = app.getCtx(dlg);
            dlg.Indeterminate = "on";
            dlg.Message = tr("区間のないスライドを、ほかの録音で埋めています…");
            app.log(dlg.Message);
            [S2, ~, msgs] = vs.organizeRecordings(app.Cfg, ctx, app.S, app.Cfg.segmentFile, "fill");
            for m = msgs', app.log(m); end
            app.applySegments(S2.text, app.Cfg.segmentFile);
            app.logNoSegment();
        end

        function logNoSegment(app)
            % 区間のないスライドの扱いをログに出す
            k = find(~app.SegSlides)';
            if isempty(k), return; end
            if app.Cfg.recFallback == "tts"
                noText = k(strlength(app.S.text(k)) == 0);
                app.log(tr("区間のないスライドは、セリフを音声合成で読みます: ") + join(string(k), ", ") + ...
                    tr("。スライドタブで書くか、「セリフを作成」(対象: セリフが空のスライド) で下書きできます。"));
                if ~isempty(noText), app.log(tr("  セリフが空 (無音になる): ") + join(string(noText), ", ")); end
            else
                app.log(tr("区間のないスライドは無音です (設定「区間のないスライド (録音)」): ") + join(string(k), ", "));
            end
        end

        function doLoadSegments(app, ~)
            % 手で直した区間の表 (CSV) を読み込む
            [f, p] = uigetfile("*.csv", tr("録音の区間の表を選択"), app.Cfg.segmentFile);
            figure(app.Fig);
            if isequal(f, 0), return; end
            file = string(fullfile(p, f));
            G = vs.readSegments(file);
            app.applySegments(vs.segmentText(G, height(app.S)), file);
            app.log(sprintf(tr("区間の表を読み込みました: %d 区間・%d 枚のスライド (%.0f 秒)。"), ...
                height(G), numel(unique(G.slide)), sum(G.end - G.start)));
        end

        function applySegments(app, text, file)
            % 区間の文をセリフにし、音声の元を録音にする。区間のあるスライドは表示だけ、ないスライドは元のセリフのまま
            G = vs.readSegments(file);
            app.SegSlides = ismember((1:height(app.S))', G.slide);
            app.S.text(app.SegSlides) = text(app.SegSlides);   % 区間の文はスライドの枚数分ある (vs.segmentText)
            app.Cfg.segmentFile = file;
            app.Cfg.voiceSource = "recording";
            app.SettingFields.voiceSource.Value = "recording";
            app.ScriptSource = "recording";
            app.Dirty = false;
            app.Clips = [];
            app.EditLang = "ja";
            app.refreshAll();
        end

        function doInsertMarkers(app, dlg)
            if app.scriptIsReadOnly(), return; end
            app.ensureImages(dlg);
            ctx = app.getCtx(dlg);
            n = 0;
            v = slc.langVar(app.Cfg.audioLang);     % 音声の言語のセリフに入れる
            for k = app.targets()
                if strlength(app.S.(v)(k)) == 0, continue; end
                [title, body] = slc.slideText(ctx, k);
                t = slc.autoMarkers(app.S.(v)(k), [title; body]);
                if t ~= app.S.(v)(k), app.S.(v)(k) = t; n = n + 1; end
            end
            app.log(sprintf(tr("%d 枚のスライドに [*語] を挿入しました。"), n));
            if n > 0, app.markDirty(); app.refreshSlide(); end
        end

        function doCheckPointer(app, dlg)
            % 表示中のスライドで、ポインタがどこを指すかを画像に描いて確かめる
            app.ensureImages(dlg);
            ctx = app.getCtx(dlg);
            k = app.Sel;
            dlg.Indeterminate = "on";
            dlg.Message = tr("ポインタの位置を探しています…");
            pts = zeros(0, 2); labels = strings(0, 1);
            if app.Cfg.pointerMode == "manual"
                P = slc.readPointerCsv(app.Cfg.pointerFile);
                P = P(P.slide == k, :);
                for i = 1:height(P)
                    pt = [P.x(i), P.y(i)];
                    if isnan(pt(1)) && strlength(P.keyword(i)) > 0, pt = slc.locate(ctx, k, P.keyword(i)); end
                    pts(end+1, :) = pt; labels(end+1) = sprintf(tr("%.1f 秒 %s"), P.time(i), P.keyword(i)); %#ok<AGROW>
                end
            else
                text = app.S.(slc.langVar(app.Cfg.audioLang))(k);   % ポインタは音声の言語のセリフで決まる
                if app.Cfg.pointerMode == "auto"
                    [title, body] = slc.slideText(ctx, k);
                    text = slc.autoMarkers(text, [title; body]);
                    app.log(tr("全自動の結果: ") + text);
                end
                [~, marks] = slc.parseMarkers(text);
                for m = marks'
                    switch m.kind
                        case "word", [pt, src] = slc.locate(ctx, k, m.word); lab = m.word;
                        case "anchor", pt = slc.anchorPoint(ctx, k, m.word); src = "\pointhere"; lab = "@" + m.word;
                        case "xy",   pt = [m.x m.y]; src = tr("座標"); lab = sprintf("%.2f,%.2f", m.x, m.y);
                        otherwise,   continue
                    end
                    if isnan(pt(1)), src = tr("見つかりません"); end
                    pts(end+1, :) = pt; labels(end+1) = lab + " (" + src + ")"; %#ok<AGROW>
                end
            end
            app.refreshSlide();
            app.drawMarks(pts, labels);
            if isempty(labels)
                app.log(sprintf(tr("スライド %d にポインタの指定はありません。"), k));
            else
                list = join(string(1:numel(labels))' + ". " + labels(:), " / ");
                app.log(sprintf(tr("スライド %d のポインタ: %s"), k, list));
            end
        end

        function drawMarks(app, pts, labels)
            % ポインタの位置 (ページ比率) を画像上に番号付きの円で描く
            cb = app.contentBox(app.Sel);
            ax = app.Axes;
            delete(findobj(ax, Tag="mark"));
            hold(ax, "on");
            for i = 1:size(pts, 1)
                if isnan(pts(i, 1)), continue; end
                x = cb(1) + pts(i, 1) * cb(3); y = cb(2) + pts(i, 2) * cb(4);
                plot(ax, x, y, "o", MarkerSize=18, LineWidth=2.5, Color=[1 0.1 0.1], Tag="mark", HitTest="off");
                if strlength(labels(1)) > 0
                    text(ax, x + 16, y - 16, string(i), Color=[1 0.1 0.1], FontWeight="bold", ...
                        FontSize=14, Tag="mark", HitTest="off");
                end
            end
            hold(ax, "off");
        end

        function doAudio(app, dlg)
            app.ensureImages(dlg);
            dlg.Message = tr("音声を生成しています…");
            [app.Clips, msgs] = vs.makeTimeline(app.S, app.Imgs, app.Cfg, app.D, ...
                @(k, n) progress(dlg, k, n, tr("音声")));
            for m = msgs', app.log(tr("注意: ") + m); end
            total = (app.Clips(end).start + app.Clips(end).dur) / app.Cfg.fps;
            nPtr = sum(arrayfun(@(c) sum(~isnan([c.pointer.x])), app.Clips));
            app.log(sprintf(tr("音声を生成しました (合計 %s、ポインタ %d 回)。"), fmtSec(total), nPtr));
            app.refreshList();
        end

        function doXml(app, dlg)
            app.doAudio(dlg);
            dlg.Message = tr("XML と字幕 (SRT) を書き出しています…");
            [files, msgs] = vs.writeOutputs(app.Clips, app.Cfg, "xml");
            for m = msgs', app.log(tr("注意: ") + m); end
            for f = files', app.log(tr("出力: ") + f); end
        end

        function doVideo(app, dlg)
            app.doAudio(dlg);
            dlg.Message = tr("動画を書き出しています…");
            dlg.Value = 0;
            [files, msgs] = vs.writeOutputs(app.Clips, app.Cfg, "video", @(k, n) progress(dlg, k, n, tr("動画")));
            for m = msgs', app.log(tr("注意: ") + m); end
            [~, smsgs] = slc.signOutputs(files, App="VoicedSlide " + extractBefore(vs.version() + " ", " "), Parent=app.Fig);   % 設定で入れてあるときだけ
            for m = smsgs', app.log(m); end
            mp4 = files(endsWith(files, ".mp4", IgnoreCase=true));   % files の最後は HTML のことがある
            if isempty(mp4), mp4 = files(end); end
            app.log(tr("動画: ") + mp4(1) + ternary(app.Cfg.subTrack && app.Cfg.subLangs ~= "none", ...
                tr(" (字幕トラック: ") + app.Cfg.subLangs + ")", ""));
            app.log(tr("注意: 合成音声は動画の一部として使い、音声だけの配布や声の学習には使わないでください。") + ...
                tr("規約はエンジンごとに違います (MANUAL.md の 12 章)。"));
        end

        function doAll(app, dlg)
            % 設定「すべて実行で作るもの」に従って、Premiere 用 XML と MP4 を作る
            if ismember(app.Cfg.outputs, ["both", "premiere"]), app.doXml(dlg); end
            if ismember(app.Cfg.outputs, ["both", "mp4"]), app.doVideo(dlg); end
            app.log(tr("すべて完了しました: ") + app.Cfg.outDir);
        end

        function checkEnv(app, force)
            % 使える機能を調べ、使えない選択肢を設定から外す (起動時とヘルプの「もう一度確認する」)
            % 調べるのに 10〜20 秒かかるので、結果を 1 日保存し、起動時はそれを使う
            arguments
                app
                force logical = false
            end
            cache = fullfile(prefdir, "voicedslide_env.mat");
            env = [];
            if ~force && isfile(cache)
                c = load(cache);
                if isfield(c, "env") && datetime("now") - c.checked < days(1) && c.version == vs.version() && ...
                        isfield(c, "lang") && c.lang == slc.uiLang()        % 結果の文は画面の言語で作るので、言語が違えば調べ直す
                    env = c.env;
                    app.log(tr("前回 (") + string(c.checked, "M/d HH:mm") + tr(") の確認結果を使います。") + ...
                        tr("ソフトを入れたときは「ヘルプ / 使える機能」で確認し直してください。"));
                end
            end
            if isempty(env)
                app.log(tr("使える機能を確認しています (10〜20 秒)…"));
                drawnow
                env = vs.checkEnvironment(app.Cfg);
                checked = datetime("now"); version = vs.version(); lang = slc.uiLang();
                try
                    save(cache, "env", "checked", "version", "lang");
                catch
                end
            end
            app.Env = env;
            app.applyAvailability();
            T = app.Env.items;
            [need, ~] = eitherText(T);
            T.need = need;
            either = startsWith(T.need, tr("どちらか必須"));
            sat = false(height(T), 1);                      % 組のどちらかが使えれば、使えない側は知らせない
            for i = find(either)'
                sat(i) = any(T.ok(T.group == T.group(i) & either));
            end
            ng = T(~T.ok & T.need ~= tr("任意") & ~sat, :);
            for i = 1:height(ng)
                app.log(sprintf(tr("注意: %s が使えません (%s)。%s"), ng.name(i), ng.need(i), ng.detail(i)));
            end
            app.log(sprintf(tr("確認しました (使える %d / %d 項目)。詳しくは「ヘルプ / 使える機能」。"), sum(T.ok), height(T)));
        end

        function applyAvailability(app)
            % 使えない選択肢を外す。今の設定が使えなければ、使える最初の選択肢に切り替える
            h = app.Env.has;
            local = app.Cfg.localOnly;                   % 「ローカルだけで処理する」: 外に送る選択肢を外す
            cmdOk = contains(app.Cfg.ttsCommand, "{in}") && contains(app.Cfg.ttsCommand, "{out}");
            if ~cmdOk && isfield(app.Env, "ttsCommand") && app.Env.ttsCommand ~= ""
                app.Cfg.ttsCommand = app.Env.ttsCommand;   % 入っている音声合成のツールを使う (Windows 以外)
                app.SettingFields.ttsCommand.Value = app.Cfg.ttsCommand;
                app.log(tr("設定「外部コマンド」に、見つけた音声合成のコマンドを入れました: ") + app.Cfg.ttsCommand);
            end
            masks = struct( ...
                converter = [h.photoshop, h.poppler], ...                       % photoshop / pdftoppm
                ttsEngine = [h.systemSpeech, h.winrt, h.cloud && ~local, h.cloud && ~local, true, isfield(h, "sovits") && h.sovits, isfield(h, "sbv2") && h.sbv2, isfield(h, "kokoro") && h.kokoro, isfield(h, "pyopenjtalk") && h.pyopenjtalk], ... % windows / winrt / microsoft / google / command / sovits / sbv2 / kokoro / pyopenjtalk
                llmProvider = [h.openai && ~local, h.ollama], ...               % openai / ollama
                outputs = [h.ffmpeg && h.premiere, h.ffmpeg, h.premiere], ...   % both / mp4 / premiere
                pointerOutput = [h.ffmpeg, h.premiere, h.ffmpeg && h.premiere]); % mp4 / premiere / both
            for name = string(fieldnames(masks))'
                dd = app.SettingFields.(name);
                m = masks.(name);
                if ~any(m)                              % どれも使えないときは選べないことを示す
                    dd.Items = {char(tr("(使えません。「ヘルプ / 使える機能」を参照)"))};
                    dd.ItemsData = {''};
                    dd.Enable = "off";
                    continue
                end
                dd.Enable = "on";
                dd.Items = dd.UserData.items(m);
                dd.ItemsData = dd.UserData.data(m);
                if ~ismember(app.Cfg.(name), dd.ItemsData)
                    old = app.Cfg.(name);
                    app.Cfg.(name) = dd.ItemsData(1);
                    app.log(sprintf(tr("設定「%s」を %s から %s に変えました (使えないため)。"), name, old, app.Cfg.(name)));
                end
                dd.Value = app.Cfg.(name);
            end
            app.refreshVoices();
            % LLM を使う生成方法 (全自動・翻訳の下書き) は、LLM が使えるときだけ
            gm = app.GenMethod;
            llm = (h.openai && ~local) || h.ollama;
            m = [true, llm, llm];
            gm.Items = gm.UserData.items(m); gm.ItemsData = gm.UserData.data(m);
            app.SettingFields.useOcr.Enable = ternary(h.vision, "on", "off");
            if ~h.vision, app.Cfg.useOcr = false; app.SettingFields.useOcr.Value = false; end
            app.SettingFields.subTrack.Enable = ternary(h.ffmpeg, "on", "off");
            app.updateEnables();
        end

        function updateEnables(app)
            % 今の状態 (PDF・セリフ・設定・使えるツール・録音中) で押せないボタンを無効にし、理由をツールチップに出す
            if isempty(fieldnames(app.Btn)), return; end
            n = height(app.S);
            pdf = strlength(app.Cfg.pdfFile) > 0;
            ro = ismember(app.ScriptSource, ["pdf", "pptx"]) || (app.ScriptSource == "recording" && all(app.SegSlides));
            h = struct(ffmpeg=true, latex=true, powerpoint=true);   % 環境を調べる前は止めない
            if ~isempty(app.Env), h = app.Env.has; end
            noPdf = tr("PDF (か TeX・pptx) を開いてください");
            roMsg = tr("セリフは元のファイル (TeX・pptx・録音の区間の表) から読んだもので、ここでは変えられません");
            ptrOff = tr("設定の「ポインタのモード」が「なし」です");
            rules = {
                "stop",            true, ""
                "micTest",         true, ""
                "trainVoice",      app.Cfg.trainText ~= "script" || (n > 0 && any(strlength(app.S.text) > 0)), ternary(n == 0, noPdf, tr("セリフがありません (設定の［学習用の声で読む文］を「組み込みの文」にすると、資料が無くても録れます)"))
                "openPdf",         true, ""                     % 録音中だけ止める
                "loadScript",      true, ""
                "outDir",          true, ""
                "openProject",     true, ""
                "images",          pdf, noPdf
                "audio",           pdf, noPdf
                "xml",             pdf, noPdf
                "mp4",             pdf && h.ffmpeg, ternary(pdf, tr("ffmpeg がありません (「ヘルプ / 使える機能」)"), noPdf)
                "all",             pdf, noPdf
                "recompile",       (strlength(app.Cfg.texFile) > 0 && h.latex) || (strlength(app.Cfg.pptxFile) > 0), ...
                                   tr("「PDF…」で .tex か .pptx を開いたときに使います (TeX は LaTeX が必要)")
                "saveScript",      n > 0 && ~ro, ternary(n > 0, roMsg, tr("セリフがありません"))
                "saveScriptAs",    n > 0, tr("セリフがありません")
                "saveProject",     pdf, noPdf
                "prev",            app.Sel > 1, tr("最初のスライドです")
                "next",            app.Sel < n, tr("最後のスライドです")
                "preview",         n > 0, noPdf
                "checkPointer",    n > 0 && app.Cfg.pointerMode ~= "off", ternary(n > 0, ptrOff, noPdf)
                "generate",        n > 0 && ~ro, ternary(n > 0, roMsg, noPdf)
                "showRef",         n > 0 && strlength(app.Cfg.refFile) > 0, ternary(n > 0, tr("参考セリフのファイルかフォルダを選んでください"), noPdf)
                "exportPrompt",    n > 0 && ~app.Cfg.localOnly, ternary(n > 0, tr("「ローカルだけで処理する」がオンです (設定)"), noPdf)
                "importNarration", n > 0 && ~ro, ternary(n > 0, roMsg, noPdf)
                "organize",        pdf && strlength(app.Cfg.recordings) > 0, ternary(pdf, tr("録音と文字起こしのフォルダかファイルを選んでください"), noPdf)
                "transcribe",      strlength(app.Cfg.recordings) > 0 && (~isfield(h, "asr") || h.asr || app.Cfg.asrEngine == "command"), ...
                                   ternary(strlength(app.Cfg.recordings) > 0, tr("Whisper が見つかりません (「ヘルプ / 使える機能」)"), tr("録音のフォルダかファイルを選んでください"))
                "loadSegments",    pdf, noPdf
                "rewrite",         pdf && strlength(app.Cfg.recordings) > 0 && app.Cfg.llmProvider == "ollama" && ~ismember(app.ScriptSource, ["pdf", "pptx"]), ...
                                   ternary(app.Cfg.llmProvider ~= "ollama", tr("LLM を Ollama (PC の中) にしてください (講義の書き起こしを外に出さないため)"), ...
                                   ternary(ismember(app.ScriptSource, ["pdf", "pptx"]), roMsg, tr("録音と文字起こしのフォルダかファイルを選んでください")))
                "voiceSamples",    strlength(app.Cfg.segmentFile) > 0 && isfile(app.Cfg.segmentFile), ...
                                   tr("先に「録音から整理」で区間の表を作ってください")
                "fillSegments",    app.ScriptSource == "recording" && any(~app.SegSlides) && strlength(app.Cfg.recordings) > 0, ...
                                   tr("録音から整理した後、区間のないスライドがあるときに使います")
                "insertMarkers",   n > 0 && ~ro && app.Cfg.pointerMode ~= "off", ternary(n == 0, noPdf, ternary(ro, roMsg, ptrOff))
                "exportPointer",   n > 0 && app.Cfg.pointerMode ~= "off", ternary(n > 0, ptrOff, noPdf)
                "restart",         app.Cfg.uiLang ~= slc.uiLang(), tr("左の欄で、今と違う言語を選ぶと押せます")
                };
            recording = ~isempty(app.Recorder);
            for i = 1:size(rules, 1)
                b = app.Btn.(rules{i, 1});
                if ~isfield(b.UserData, "tip"), b.UserData = struct(tip=string(b.Tooltip)); end
                ok = rules{i, 2};
                why = string(rules{i, 3});
                if recording && ~ismember(rules{i, 1}, ["prev", "next", "stop"])
                    ok = false; why = tr("録音中です (「■ 録音終了」で止めてください)");
                end
                b.Enable = ternary(ok, "on", "off");
                b.Tooltip = ternary(ok, b.UserData.tip, why);
            end
            % 規則の表にないボタン (タブの中のファイル選び・辞書など) も、録音中は止める
            listed = cellfun(@(f) app.Btn.(f), fieldnames(app.Btn));
            others = findall(app.Fig, Type="uibutton");
            others = others(~ismember(others, [listed; app.RecButton]));
            set(others, Enable=ternary(recording, "off", "on"));
            % アフレコの録音は、音声の元が「アフレコ」で画像があるときだけ (録音中は止めるために押せる)
            canRec = recording || (n > 0 && ~isempty(app.Imgs) && app.Cfg.voiceSource == "takes");
            app.RecButton.Enable = ternary(canRec, "on", "off");
            if ~isfield(app.RecButton.UserData, "tip"), app.RecButton.UserData = struct(tip=string(app.RecButton.Tooltip)); end
            if canRec
                app.RecButton.Tooltip = app.RecButton.UserData.tip;
            elseif app.Cfg.voiceSource ~= "takes"
                app.RecButton.Tooltip = tr("設定の「音声の元」を「自分の声で吹き込む」にすると吹き込めます");
            else
                app.RecButton.Tooltip = tr("先に PDF を開いて画像化してください");
            end
            app.refreshSteps();
        end

        function showHelp(app)
            % バージョンと、使える機能の一覧を表示する (使える: 寒色 / 使えない: 暖色の薄い塗り)
            if isempty(app.Env), app.checkEnv(); end
            if ~isempty(app.HelpFig) && isvalid(app.HelpFig), delete(app.HelpFig); end
            f = uifigure(Name=tr("VoicedSlide ヘルプ"), Position=[160 120 900 600], Icon=logoFile());
            theme(f, app.Cfg.theme);
            app.HelpFig = f;
            g = uigridlayout(f, [5 1], RowHeight={64, "fit", "fit", "1x", 30});
            head = uigridlayout(g, [1 2], ColumnWidth={"1x", 64}, Padding=[12 4 8 4], Tag="helpHead");
            uilabel(head, FontSize=18, FontWeight="bold", Tag="helpTitle", Text="VoicedSlide " + vs.version() + newline + ...
                tr("新潟大学 MSIP Lab (村松 正吾)"));
            uiimage(head, ImageSource=logoFile(), ScaleMethod="fit", Tag="logo");
            uilabel(g, WordWrap="on", Text=tr("PDF (または beamer の TeX・PowerPoint) とセリフから、ナレーション付きの動画を作ります。") + ...
                tr("下の表は、この PC で使える機能です。「必要」が「必須」の項目は全部、「どちらか必須」は ( ) の 2 つのどちらか、「いずれか 1 つ必須」は同じ区分のどれか 1 つが必要です (音声の元は、音声合成のどれかか、マイクで吹き込むか。講義の録音を使うときはどれも要りません)。") + ...
                tr("使えない選択肢は、設定の一覧から外しています。"));
            T = app.Env.items;
            key = uigridlayout(g, [1 4], ColumnWidth={110, 110, 150, "1x"}, Padding=0);
            uilabel(key, Text=tr(" ✓ 使える"), Tag="helpOk", HorizontalAlignment="center");
            uilabel(key, Text=tr(" ✗ 使えない"), Tag="helpNg", HorizontalAlignment="center");
            uilabel(key, Text=tr("–  ほかで足りている"), Tag="helpOk", HorizontalAlignment="center");
            uilabel(key, Text=sprintf(tr("使える %d / %d 項目"), sum(T.ok), height(T)), Tag="muted");
            [need, detail, sat] = eitherText(T);         % 「どちらか必須」に組の相手の名前を入れる
            mark = repmat("✗", height(T), 1); mark(T.ok) = "✓"; mark(sat) = "–";   % ほかで足りている行は「–」(問題ではない)
            uitable(g, Data=table(T.group, T.name, need, mark, detail), RowName={}, Tag="helpTable", ...
                ColumnName={tr("区分"), tr("項目"), tr("必要"), tr("状態"), tr("詳細")}, ColumnWidth={110, 230, 200, 56, "auto"}, ...
                UserData=T.ok | sat);                    % 塗り: 使える・ほかで足りている = 寒色、使えない = 暖色
            row = uigridlayout(g, [1 4], ColumnWidth={140, 160, "1x", 100}, Padding=0);
            uibutton(row, Text=tr("マニュアルを開く"), ButtonPushedFcn=@(~, ~) openDoc(fullfile(vs.appRoot(), "MANUAL.md")));
            uibutton(row, Text=tr("もう一度確認する"), Tag="primaryButton", ButtonPushedFcn=@(~, ~) app.recheckEnv(f));
            uilabel(row, Text="");
            uibutton(row, Text=tr("閉じる"), ButtonPushedFcn=@(~, ~) delete(f));
            f.ThemeChangedFcn = @(~, ~) app.styleHelp();
            app.styleHelp();
        end

        function styleHelp(app)
            % ヘルプ画面の色: 帯と見出しは基調色、表の行は使える (寒色) / 使えない (暖色) の薄い塗り
            f = app.HelpFig;
            th = slc.uiTheme(f.Theme.BaseColorStyle);
            set(findall(f, Tag="helpHead"), BackgroundColor=th.primaryPale);
            set(findall(f, Tag="helpTitle"), FontColor=th.primary);
            set(findall(f, Tag="helpOk"), BackgroundColor=th.okFill, FontColor=th.okText);
            set(findall(f, Tag="helpNg"), BackgroundColor=th.ngFill, FontColor=th.ngText);
            set(findall(f, Tag="muted"), FontColor=th.muted);
            set(findall(f, Tag="primaryButton"), BackgroundColor=th.primaryPale, FontColor=th.primary);
            setLogo(findall(f, Tag="logo"), th);
            t = findall(f, Tag="helpTable");
            removeStyle(t);
            ok = t.UserData;
            if any(ok), addStyle(t, uistyle(BackgroundColor=th.okFill), "row", find(ok)); end
            if any(~ok), addStyle(t, uistyle(BackgroundColor=th.ngFill), "row", find(~ok)); end
            if any(ok), addStyle(t, uistyle(FontColor=th.okText, FontWeight="bold"), "cell", [find(ok), repmat(4, nnz(ok), 1)]); end
            if any(~ok), addStyle(t, uistyle(FontColor=th.ngText, FontWeight="bold"), "cell", [find(~ok), repmat(4, nnz(~ok), 1)]); end
        end

        function recheckEnv(app, f)
            delete(f);
            app.checkEnv(true);
            app.showHelp();
        end

        function doExportPointer(app, dlg)
            if isempty(app.Clips) || numel(app.Clips) ~= height(app.S), app.doAudio(dlg); end
            [p, name] = fileparts(app.Cfg.pdfFile);
            [fn, d] = uiputfile("*.csv", tr("ポインタ指定を書き出し"), fullfile(p, name + "_pointer.csv"));
            figure(app.Fig);
            if isequal(fn, 0), return; end
            f = string(fullfile(d, fn));
            vs.writePointerCsv(f, app.Clips);
            app.log(tr("ポインタ指定を書き出しました: ") + f + tr(" (手動モードで使えます)"));
        end

        function doPreview(app, dlg)
            app.stopAudio();
            if height(app.S) == 0, return; end
            k = app.Sel;
            dlg.Indeterminate = "on";
            dlg.Message = sprintf(tr("スライド %d の音声を合成しています…"), k);
            r = app.S.rate(k); if isnan(r), r = 1; end
            [plain, marks, sounds] = slc.parseMarkers(app.S.(slc.langVar(app.Cfg.audioLang))(k));
            if app.Cfg.voiceSource == "takes"
                [y, clicks, took] = vs.takeAudio(app.Cfg, k);
                if took
                    if abs(app.Cfg.rate * r - 1) > 1e-6, y = stretchAudio(y, app.Cfg.rate * r); clicks(:, 1) = clicks(:, 1) / (app.Cfg.rate * r); end
                    mp = [marks([marks.kind] ~= "hide").pos];
                    [y, extra] = app.previewSounds(y, k, struct(TextLength=strlength(plain), MarkPos=mp, ...
                        Sounds=struct(pos={sounds.pos}, name={sounds.name}), Clicks=clicks(:, 1)));
                    app.Player = audioplayer(y, app.Cfg.sampleRate);
                    play(app.Player);
                    app.log(sprintf(tr("スライド %d の吹き込みを試聴中 (%s。ポインタ %d 回)。"), k, ...
                        fmtSec(numel(y) / app.Cfg.sampleRate), size(clicks, 1)) + extra);
                    app.warnNoSound();
                    return
                elseif app.Cfg.takeFallback == "silent"
                    app.log(sprintf(tr("スライド %d はまだ吹き込んでいません (無音になります)。"), k));
                    return
                end
            end
            D = app.D;
            if ismember("lang", D.Properties.VariableNames), D = D(D.lang == app.Cfg.audioLang, :); end
            % ポインタと効果音の印の位置を、読み替えた文の位置に移す (vs.buildClips と同じ)
            [tts, p] = slc.ttsText(plain, struct(pos=num2cell([[marks.pos], [sounds.pos]]')), D);
            [y, words] = slc.speechAudio(k, tts, app.Cfg.rate * r, ...
                app.Cfg, fullfile(app.Cfg.outDir, "audio", "cache"));
            if isempty(y)
                app.log(sprintf(tr("スライド %d はセリフが空です。"), k));
                return
            end
            p = reshape(p, 1, []); mp = p(1:numel(marks));
            [y, extra] = app.previewSounds(y, k, struct(Words=words, TextLength=strlength(tts), ...
                MarkPos=mp([marks.kind] ~= "hide"), Sounds=struct(pos=num2cell(p(numel(marks) + 1:end)), name=reshape({sounds.name}, 1, []))));   % 印が無いと {sounds.name} が 0×0 で pos (1×0) と大きさが合わなかった
            app.Player = audioplayer(y, app.Cfg.sampleRate);
            play(app.Player);
            app.log(sprintf(tr("スライド %d を試聴中 (%s)。"), k, fmtSec(numel(y) / app.Cfg.sampleRate)) + extra);
            app.warnNoSound();
        end

        function [y, extra] = previewSounds(app, y, k, o)
            % BGM か効果音を使うときは、動画と同じ前後の無音・効果音・BGM を付ける (vs.previewMix)
            extra = "";
            if ~vs.soundLayers(app.Cfg, struct(sounds={o.Sounds})), return; end
            args = namedargs2cell(o);
            [y, exact] = vs.previewMix(y, k, app.S(k, :), app.Cfg, args{:}, Clips=app.Clips);
            extra = ternary(slc.uiLang() == "ja", "", " ") + tr("BGM・効果音入り。");   % 英語は文の間に空白
            if strlength(app.Cfg.bgmFile) > 0 && ~exact
                extra = extra + tr("BGM は曲の始めから (［③ 音声生成］の後は動画と同じ位置から)。");
            end
        end

        function dd = micDropdown(app, parent)
            % マイクを選ぶ欄 (設定の「マイク」と同じ。変えたら設定にも入れる)。マイクのテスト・学習用の声の窓に置く
            dd = uidropdown(parent, Items=tr("システムの既定"), ItemsData="", Value="", ...
                Tooltip=tr("録るマイク。会議用のスピーカーフォンや PC の内蔵マイクより、口元で使うマイク (有線のヘッドセットなど) が向いています。後からつないだマイクも、開くと一覧に出ます"), ...
                ValueChangedFcn=@(src, ~) app.onMicChosen(src.Value), DropDownOpeningFcn=@(src, ~) app.fillMics(src));
            app.fillMics(dd);
        end

        function fillMics(app, dd)
            % マイクの選択肢を作り直す。録音・再生していなければ audiodevreset で機器を読み直す (後からつないだマイク)
            [names, ~, keys] = slc.micDevices(Refresh=~app.audioBusy());
            dd.Items = names; dd.ItemsData = keys;
            if isstruct(dd.UserData), dd.UserData = struct(items=names, data=keys); end   % 設定の欄 (applyAvailability の控え)
            v = app.Cfg.micName; if ~ismember(v, keys), v = ""; end
            dd.Value = v;
        end

        function busy = audioBusy(app)
            % 録音・再生中か (audiodevreset で壊さないように)
            busy = ~isempty(app.Recorder) || (~isempty(app.Player) && isvalid(app.Player) && isplaying(app.Player));
            for W = {app.Train, app.MicWin}
                w = W{1};
                if isstruct(w) && isfield(w, "rec") && ~isempty(w.rec) && isvalid(w.rec) && isrecording(w.rec), busy = true; end
            end
        end

        function onMicChosen(app, key)
            % 窓でマイクを選んだら、設定と、設定タブの欄にも入れる (次に録るときから使う)
            app.Cfg.micName = key;
            app.fillMics(app.SettingFields.micName);
            app.log(tr("マイクを「") + ternary(key == "", tr("システムの既定"), key) + tr("」にしました。"));
            app.trainMicInfo();
            if isfield(app.MicWin, "fig") && isvalid(app.MicWin.fig), app.micShowVolume(vs.micVolume(key)); end
        end

        function go = confirmMic(app, parent)
            % マイクから録れそうか確かめ、録れないなら理由を出して、やめるか (それでも録るか) を聞く
            [ok, why] = slc.hasSoundInput();
            go = true;
            if ok || app.MicConfirmed, return; end          % 「それでも録る」を選んだ後は聞かない
            app.log(tr("注意: ") + why + "。");
            msg = why + tr("。このまま録っても、無音か、マイクではない音になります。VNC などで遠くから使っているときは、手元のマイクの音は届きません。") + ...
                tr("マイクのある PC (Windows など) で録ってください。");
            c = uiconfirm(parent, msg, tr("マイクが使えません"), Options=[tr("やめる"), tr("それでも録る")], ...
                DefaultOption=1, CancelOption=1, Icon="warning");
            go = c == tr("それでも録る");
            app.MicConfirmed = go;
        end

        function warnNoSound(app)
            % 音が聞こえない PC (出口のない仮の出力・出力の機器なし) なら、理由と聞き方を知らせる (起動中 1 回はダイアログも)
            [ok, why] = vs.hasSoundOutput();
            if ok, return; end
            msg = why + tr("。再生はしていますが、この PC では聞こえません。VNC などで遠くから使っているときは、音は届きません。") + ...
                tr("Windows など音の出る PC のアプリで試聴するか、出力先の音声 (audio/slideNN.wav) をその PC で開いてください。");
            app.log(tr("注意: ") + msg);
            if ~app.SoundWarned
                app.SoundWarned = true;
                uialert(app.Fig, msg, tr("音が聞こえません"), Icon="warning");
            end
        end

        function stopAudio(app)
            if ~isempty(app.Player) && isvalid(app.Player), stop(app.Player); end
            if ~isempty(app.Recorder), app.stopRecording(); end
        end

        function onRecord(app)
            % アフレコ: 録音を始める / 止めて保存する
            if ~isempty(app.Recorder), app.stopRecording(); return; end
            if height(app.S) == 0 || isempty(app.Imgs)
                app.log(tr("先に PDF を開いて画像化してください。")); return
            end
            if ~app.confirmMic(app.Fig), return; end
            app.stopAudio();
            try
                rec = audiorecorder(48000, 16, 1, app.micId());
            catch err
                app.log(tr("マイクを使えません: ") + err.message); return
            end
            app.Recorder = rec; app.RecSlide = app.Sel; app.RecClicks = zeros(0, 3);
            rec.TimerPeriod = 0.1;                      % 入力の大きさ・波形・スペクトログラム
            rec.TimerFcn = @(~, ~) app.recMeter();
            app.meterShow(true, rec.SampleRate);
            record(rec);
            app.RecButton.Text = tr("■ 録音終了"); recLook(app.RecButton, slc.uiTheme(app.Fig.Theme.BaseColorStyle), true);
            app.updateEnables();
            app.ClickLabel.Text = tr("録音中: セリフを読んでください。スライドをクリックすると、その時刻にポインタが指します");
            if app.Cfg.voiceSource ~= "takes"
                app.log(tr("注意: 吹き込みを動画に使うには、設定の「音声の元」を「自分の声で吹き込む」にしてください。"));
            end
            app.log(sprintf(tr("スライド %d を録音しています。終わったら「■ 録音終了」(次のスライドに移っても止まります)。"), app.Sel));
        end

        function recMeter(app)
            % 録音中の入力の大きさ (最後の 0.3 秒のいちばん大きい所)。-3 dBFS を超えたら音割れの手前として色を変える
            rec = app.Recorder;
            if isempty(rec) || ~isvalid(app.Fig), return; end
            x = getaudiodata(rec, "int16");
            app.meterUpdate(x);
            n = min(numel(x), round(0.3 * rec.SampleRate));
            if n == 0, return; end
            pk = 20 * log10(max(double(max(abs(x(end-n+1:end)))) / 32768, 1e-6));
            bars = max(0, min(20, round((pk + 60) / 3)));             % -60〜0 dBFS を 20 段
            th = slc.uiTheme(app.Fig.Theme.BaseColorStyle);
            msg = tr("録音中 (スライドをクリックするとポインタが指します)  入力 ") + string(repmat('|', 1, bars)) + ...
                string(repmat('.', 1, 20 - bars)) + sprintf(" %.0f dBFS", pk);
            if pk > -3
                app.ClickLabel.Text = msg + tr("  音割れに注意 (入力の音量を下げてください)");
                app.ClickLabel.FontColor = th.ngText;
            else
                app.ClickLabel.Text = msg;
                app.ClickLabel.FontColor = th.muted;
            end
        end

        function id = micId(app)
            % 設定のマイク (名前) の今の ID。つながっていない機器 (外した・別の PC で保存したプロジェクト) ならシステムの既定
            id = -1;
            if app.Cfg.micName == "", return; end
            [~, ids, keys] = slc.micDevices(Refresh=~app.audioBusy());
            k = find(keys == app.Cfg.micName, 1);
            if isempty(k)
                app.log(tr("設定のマイク「") + app.Cfg.micName + tr("」がつながっていないので、システムの既定のマイクを使います。"));
            else
                id = ids(k);
            end
        end

        function onMicTest(app)
            % マイクのテストの窓。窓を開いても自動では始めず、［スタート］を待つ (心の準備ができる前に数え始めないように):
            %   ［スタート］→ 🤫 黙る 3 秒 (部屋の雑音。数字は出さない) → ✓ 測りました → 例文を出して［読む準備ができた］を待つ
            %   → 3・2・1 → 合図の音 → 🎙 どうぞ → 読んで［読み終えた］(5〜30 秒) → 判定・スペクトル・録った声の再生 (保存しない)
            % 大きなボタン 1 つ (Space でも押せる) で進む。Esc・［閉じる］で窓を閉じる (途中なら取り消す)
            app.stopAudio();
            if isfield(app.MicWin, "fig") && isvalid(app.MicWin.fig), figure(app.MicWin.fig); return; end
            if ~app.confirmMic(app.Fig), return; end
            b = app.Btn.micTest;
            restore = app.opening(b);                       % 開くまで、本体のボタンを「開いています…」にして押せなくする
            f = uifigure(Name=tr("マイクと部屋のテスト (VoicedSlide)"), Position=[160 100 980 640], Icon=logoFile(), Visible="off");
            theme(f, app.Cfg.theme);
            g = uigridlayout(f, [7 1], RowHeight={28, "fit", 64, "1x", 0, "fit", 40}, Padding=12, RowSpacing=8);
            mr = uigridlayout(g, [1 5], ColumnWidth={"fit", 340, "fit", "1x", 150}, Padding=0, ColumnSpacing=8);   % マイクを選ぶ
            uilabel(mr, Text=tr("マイク"), FontWeight="bold", Tooltip=tr("替えたら［スタート］か［もう一度テストする］でテストし直します"));
            app.micDropdown(mr);
            % 入力の音量 (OS の設定。マイクレベルをアプリから調整する)
            uilabel(mr, Text=tr("入力の音量"), FontWeight="bold");
            volS = uislider(mr, Limits=[0 100], MajorTicks=[], MinorTicks=[], Enable="off", ...
                Tooltip=tr("OS の設定の、このマイクの入力の音量を変えます (アプリを閉じても残ります)"), ...
                ValueChangedFcn=@(src, ~) app.micSetVolume(Scalar=src.Value / 100));
            vl = uilabel(mr, Text="", Tag="muted");
            guide = uilabel(g, Text="", Tag="muted", WordWrap="on");
            status = uilabel(g, Text="", FontSize=34, FontWeight="bold", HorizontalAlignment="center", Tag="section");
            line = uilabel(g, Text="", FontSize=20, WordWrap="on", HorizontalAlignment="center", VerticalAlignment="center");
            result = uitextarea(g, Editable="off", Value="", FontSize=12); result.Layout.Row = 6;
            bt = uigridlayout(g, [1 3], ColumnWidth={"1x", 260, 100}, Padding=0); bt.Layout.Row = 7;
            vb = uibutton(bt, Text="", Visible="off", ButtonPushedFcn=@(~, ~) app.micVolumeFix());   % 結果に合わせて入力の音量を変える
            go = uibutton(bt, Text=tr("スタート"), FontWeight="bold", FontSize=14, Tag="primaryFill", ...
                ButtonPushedFcn=@(~, ~) app.micFlag("go"));
            cb = uibutton(bt, Text=tr("閉じる"), Tooltip=tr("テストの途中でも閉じられます (Esc でも取り消せます)"), ButtonPushedFcn=@(~, ~) close(f));
            plain = {cb.BackgroundColor, cb.FontColor};
            th = slc.uiTheme(app.Fig.Theme.BaseColorStyle);
            go.BackgroundColor = th.fill; go.FontColor = th.onPrimary;
            M = app.makeMeter(g, 5, "below");
            g.RowHeight{5} = 160; M.keep = true;          % 録り始めに上の文が動かないように
            app.meterIdle(M);
            app.MicWin = struct(fig=f, status=status, line=line, guide=guide, result=result, go=go, closeBtn=cb, plain={plain}, volSlider=volS, volLabel=vl, volBtn=vb, volFix=0, ...
                meter=M, mainMeter=app.Meter, cancel=false, goFlag=false, running=false, restore=restore);
            f.KeyPressFcn = @(~, e) app.micKey(e);
            f.CloseRequestFcn = @(~, ~) app.micClose();
            app.micReady();
            f.Visible = "on";                              % 部品をそろえてから見せる (開くのを速く見せる)
            app.micShowVolume(vs.micVolume(app.Cfg.micName));   % 見せてから読む (Windows では 1〜2 秒)
            restore();
            app.micRun();
        end

        function restore = opening(~, b)
            % 窓を開くまでの間、本体のボタンを「開いています…」にして押せなくする。restore() で元に戻す
            old = {b.Text, b.Enable};
            b.Text = tr("開いています…"); b.Enable = "off"; drawnow;
            restore = @() setIfValid(b, old);
            function setIfValid(h, o)
                if isvalid(h), h.Text = o{1}; h.Enable = o{2}; end
            end
        end

        function micReady(app)
            % 始める前の画面: 手順を見せて［スタート］を待つ
            W = app.MicWin;
            W.status.Text = tr("準備ができたら［スタート］");
            W.line.FontSize = 20; W.line.FontWeight = "normal";
            W.line.Text = join([ ...
                tr("このテストで調べるのは、マイクと部屋 (雑音・音量・音の帯域) です。読み方や声の良し悪しを調べるものではありません。"), ...
                tr("① 3 秒ほど黙ります (部屋の雑音を測ります)"), ...
                tr("② 例文が出たら目を通し、［読む準備ができた］を押します"), ...
                tr("③ 3・2・1 と合図の音のあとに、ふだんの声で読み、［読み終えた］を押します")], newline + newline);
            W.guide.Text = tr("録った声は判定と再生にだけ使い、保存しません。ボタンはクリックするか、キーボードのスペースキーで押せます。");
            W.go.Text = tr("スタート"); W.go.Enable = "on";
        end

        function micShowVolume(app, v)
            % マイクと部屋のテストの窓に、入力の音量 (OS の設定) を出す
            W = app.MicWin;
            if ~isfield(W, "volSlider") || ~isvalid(W.volSlider), return; end
            if ~v.ok
                W.volSlider.Enable = "off"; W.volLabel.Text = tr("変えられません"); W.volLabel.Tooltip = v.why; return
            end
            W.volSlider.Enable = "on"; W.volSlider.Value = round(100 * v.scalar);
            W.volLabel.Text = sprintf("%.0f%%", 100 * v.scalar) + ternary(isfinite(v.db), sprintf(" (%+.1f dB)", v.db), "");
            W.volLabel.Tooltip = tr("OS での名前: ") + v.name + ternary(isfinite(v.room), sprintf(tr("。あと %.1f dB 上げられます"), v.room), "");
        end

        function micSetVolume(app, varargin)
            % 入力の音量を変える (スライダー・結果のボタン)。OS の設定を変えるので、ログに残す
            v = vs.micVolume(app.Cfg.micName, varargin{:});
            app.micShowVolume(v);
            if v.ok
                app.log(sprintf(tr("入力の音量を %.0f%%%s にしました (%s)。"), 100 * v.scalar, ternary(isfinite(v.db), sprintf(" (%+.1f dB)", v.db), ""), v.name));
            else
                app.log(tr("入力の音量を変えられませんでした: ") + v.why);
            end
        end

        function micVolumeOffer(app, r)
            % 結果に合わせて、入力の音量を変えるボタンを出す。声が小さい (-28 dBFS 未満) なら -20 dBFS に向けて上げる
            % (いちばん大きい所が -6 dBFS を超えない分まで)。音割れの手前 (-3 超) なら -6 に向けて下げる
            W = app.MicWin; W.volBtn.Visible = "off"; app.MicWin.volFix = 0;
            if ~isfield(r, "voiceSec") || ~isfinite(r.voiceDb), return; end
            v = vs.micVolume(app.Cfg.micName); app.micShowVolume(v);
            if ~v.ok, return; end
            d = 0;
            if r.peakDb > -3 || r.clipped
                d = -6 - r.peakDb - 3 * r.clipped;
            elseif r.voiceDb < -28
                d = min(-20 - r.voiceDb, -6 - r.peakDb);
                if isfinite(v.room), d = min(d, v.room); end
            end
            d = round(d);
            if abs(d) < 2, return; end
            app.MicWin.volFix = d;
            W.volBtn.Text = sprintf(tr("入力の音量を%sてテストし直す (%+d dB)"), ternary(d > 0, tr("上げ"), tr("下げ")), d);
            W.volBtn.Tooltip = tr("OS の設定の、このマイクの入力の音量を変えて、もう一度テストします (アプリを閉じても残ります)");
            W.volBtn.Visible = "on";
        end

        function micVolumeFix(app)
            % 結果のボタン: 入力の音量を変えてから、もう一度テストする
            d = app.MicWin.volFix;
            if d == 0, return; end
            app.MicWin.volBtn.Visible = "off";
            app.micSetVolume(ChangeDb=d);
            app.micFlag("go");                               % ［もう一度テストする］と同じ
        end

        function micEmphasis(app, done)
            % 目立たせるボタン: テスト中は大きなボタン、結果の後は［閉じる］(終わり方が分かるように)
            W = app.MicWin;
            th = slc.uiTheme(app.Fig.Theme.BaseColorStyle);
            on = {th.fill, th.onPrimary};
            [a, b] = deal(W.go, W.closeBtn); if done, [a, b] = deal(b, a); end
            a.BackgroundColor = on{1}; a.FontColor = on{2}; a.FontWeight = "bold";
            b.BackgroundColor = W.plain{1}; b.FontColor = W.plain{2}; b.FontWeight = "normal";
        end

        function micKey(app, e)
            if e.Key == "escape"                            % Esc: いつでも窓を閉じる (途中なら取り消す)
                if isfield(app.MicWin, "fig") && isvalid(app.MicWin.fig), close(app.MicWin.fig); end
            elseif e.Key == "space" && isfield(app.MicWin, "go") && app.MicWin.go.Enable == "on", app.micFlag("go");
            end
        end

        function micFlag(app, what)
            if ~isfield(app.MicWin, "fig") || ~isvalid(app.MicWin.fig), return; end
            if what == "go", app.MicWin.goFlag = true; else, app.MicWin.(what) = true; end
        end

        function micStopPlayback(app)
            % マイクのテストの結果の再生を止める。止めたときの StopFcn (結果の文を書く) は外してから止める
            if ~isfield(app.MicWin, "playing"), return; end
            p = app.MicWin.playing;
            app.MicWin = rmfield(app.MicWin, "playing");
            if ~isempty(p) && isvalid(p)
                p.StopFcn = [];
                if isplaying(p), stop(p); end
            end
        end

        function micClose(app)
            app.micStopPlayback();
            W = app.MicWin;
            app.MicWin.cancel = true;
            if isfield(W, "rec") && ~isempty(W.rec) && isrecording(W.rec), stop(W.rec); end
            app.Meter = W.mainMeter;
            delete(W.fig);
            app.MicWin = struct();
        end

        function ok = micWait(app, label)
            % 大きなボタンを label にして、押される (Space) のを待つ。閉じられた・取り消されたら false
            W = app.MicWin;
            app.MicWin.goFlag = false;
            W.go.Text = label; W.go.Enable = "on";
            giveFocus(W.fig, W.go);                         % Space が窓に届くように (ログの更新・再生で入力先が外れることがある)
            ok = false;
            while true
                if ~isfield(app.MicWin, "fig") || ~isvalid(W.fig) || app.MicWin.cancel, return; end
                if app.MicWin.goFlag, break; end
                pause(0.05);
            end
            W.go.Enable = "off";
            ok = true;
        end

        function micRun(app)
            % ［スタート］を待ってから、黙る → 例文 → 読む の順に進める。終わったら［もう一度テストする］で繰り返す
            % ［もう一度テストする］のときは、手順はもう読んであるので、押したらすぐ黙る 3 秒へ (［スタート］を 2 回押させない。
            % 例文の前の［読む準備ができた］は毎回待つ)
            fs = 48000;
            if ~app.micWait(tr("スタート")), return; end
            while true
                if ~app.micOnce(fs), return; end
                if ~isfield(app.MicWin, "fig") || ~isvalid(app.MicWin.fig), return; end
                if ~app.micWait(tr("もう一度テストする")), return; end   % 結果を見せたまま待つ
            end
        end

        function ok = micOnce(app, fs)
            ok = false;
            app.micStopPlayback();                          % 前の結果の再生を止める (再生中に［もう一度テストする］を押すと、再生の終わりに
                                                            % 前の結果の文で上書きし、声が「黙る 3 秒」にも入っていた)
            W = app.MicWin;
            W.result.Value = ""; app.MicWin.cancel = false;
            app.micEmphasis(false);                         % 大きなボタンを目立たせる (結果の後は［閉じる］)
            W.volBtn.Visible = "off";
            alive = @() isfield(app.MicWin, "fig") && isvalid(app.MicWin.fig) && ~app.MicWin.cancel;
            try
                rec = audiorecorder(fs, 16, 1, app.micId());
            catch err
                W.result.Value = tr("マイクを使えません: ") + err.message + tr("。設定の「マイク」を確かめてください"); return
            end
            app.MicWin.rec = rec;
            app.Meter = W.meter;
            rec.TimerPeriod = 0.1;
            rec.TimerFcn = @(~, ~) app.meterUpdate(getaudiodata(rec, "int16"));
            % 1. 黙る 3 秒 (部屋の雑音)。数字は出さない (数えるのは読み始める前の 3・2・1 だけ)
            W.line.FontSize = 20; W.line.FontWeight = "normal";
            W.status.Text = tr("🤫 黙っていてください");
            W.line.Text = tr("部屋の雑音を測っています…");
            W.guide.Text = tr("3 秒ほど黙っている間に、部屋の雑音を測ります。");   % 前の結果の案内 (「これで終わりです」) を残さない
            app.meterShow(true, fs);
            record(rec, 3);
            while isrecording(rec)
                if ~alive(), stop(rec); return; end
                pause(0.05);
            end
            if ~alive(), return; end                        % 待つ間に閉じられた
            noise = getaudiodata(rec);
            W.status.Text = tr("✓ 部屋の雑音を測りました");
            W.line.Text = "";
            pause(1);
            if ~alive(), return; end
            % 2. 例文を見せて、［読む準備ができた］を待つ。押したら 3・2・1 → 合図の音
            % さ行・しゃ行・つ・ふ (高い音: 帯域)、ぱ行・た行・か行 (息の吹かれ)、です・ます・疑問文 (文の終わり)
            % を含む (講義の内容は入れない)
            sample = [tr("さっそく、写真の失敗を修正してみましょう。"), tr("パソコンのファイルを開き、ボタンを三回押します。"), tr("うまくいきましたか？")];
            W.status.Text = tr("次のセリフを読みます");
            W.line.FontSize = 28; W.line.FontWeight = "bold";
            W.line.Text = sentenceText(sample);
            W.guide.Text = tr("「」の中に目を通したら［読む準備ができた］を押します。3・2・1 と合図の音のあとに、ふだんの声で読み始めます。");
            if ~app.micWait(tr("読む準備ができた")), return; end
            if ~countdown(W.status, @() ~alive()), return; end
            cueSound(fs);
            if ~alive(), return; end
            % 3. 読む (［読み終えた］まで。最短 5 秒・最長 30 秒)
            W.status.Text = tr("🎙 どうぞ");
            W.guide.Text = tr("読み終えたら［読み終えた］を押します (30 秒で自動で止まります)。ボタンはクリックするか、キーボードのスペースキーで押せます。");
            app.meterShow(true, fs);
            app.MicWin.goFlag = false; W.go.Text = tr("読み終えた"); W.go.Enable = "on";
            giveFocus(W.fig, W.go);
            record(rec); t0 = tic;
            while toc(t0) < 30 && ~(app.MicWin.goFlag && toc(t0) >= 5)
                if ~alive(), stop(rec); return; end
                if app.MicWin.goFlag
                    % 読み終えた後は「どうぞ」を出さない。5 秒までは録り続ける
                    W.status.Text = sprintf(tr("■ もうすぐ止めます (あと %d 秒。短いと判定できないため)"), ceil(5 - toc(t0)));
                    W.go.Enable = "off";
                elseif isfield(app.Meter, "peakHold") && toc(t0) > 0.5
                    % 音が入っているかを言葉でも (取り込まれているかが分かるように)
                    W.status.Text = tr("🎙 どうぞ  ・  ") + ternary(app.Meter.peakHold > -45, tr("声が入っています"), tr("まだ声が入っていません"));
                end
                pause(0.05);
            end
            if ~alive(), return; end
            stop(rec); rec.TimerFcn = [];
            W.go.Enable = "off";
            W.status.Text = tr("⏳ 確かめています"); drawnow;   % 判定・図を作る間 (Windows では数秒)
            voice = getaudiodata(rec);
            r = vs.micCheck(noise, voice, fs);
            app.LastMicTest = struct(key=app.Cfg.micName, headline=r.headline, time=datetime("now"));   % 学習用の声の窓に出す
            app.trainMicInfo();
            app.meterUpdate(voice);
            app.meterSpectrum(r);
            % いちばん効く問題と直し方・次に押すボタンを、結果から作って出す (何を直すかを書く)
            W.status.Text = r.headline;
            % 終わり方・記録が残るか・何を調べたかを、目に入る所に (終わり方・人を調べているのではないこと・
            % 記録が残らないことが分かるように)
            W.guide.Text = tr("これで終わりです。［閉じる］で窓を閉じます。◎ でなくても終われます (○ ならこのまま録音でき、× でも録れます。直すのを勧めています)。") + ...
                tr("調べたのはマイクと部屋で、読み方ではありません。録った声は保存していません。結果はアプリを開いている間だけ覚え、学習用の声の窓の上に出します。");
            W.line.FontSize = 18; W.line.FontWeight = "normal";      % 直し方を、真ん中に読みやすい大きさで
            fix = r.fix; if r.ok && startsWith(r.headline, "◎"), fix = tr("直すところはありません。"); end
            [snd, why] = vs.hasSoundOutput();
            play_ = ternary(snd, tr("▶ 録った声を再生しています"), tr("録った声は、この PC では聞こえません (") + why + tr("。判定はできています)"));
            W.line.Text = fix + newline + newline + play_;
            W.result.Value = [r.lines(:); tr("(結果の一覧。録った声は保存していません)")];
            app.log(tr("マイクのテストの結果: ") + r.headline + "。" + r.fix);
            for L = r.lines', app.log("  " + L); end
            app.micEmphasis(true);
            app.micVolumeOffer(r);
            app.Player = audioplayer(voice, fs);
            app.MicWin.playing = app.Player;
            lineH = W.line;
            if snd, app.Player.StopFcn = @(~, ~) setIfValid(lineH, fix + newline + newline + tr("▶ 録った声の再生が終わりました")); end
            play(app.Player);
            ok = true;
            function setIfValid(h, t)
                if isvalid(h), h.Text = t; end
            end
        end

        function onTrainVoice(app)
            % 学習用の声を録る窓: セリフを 1 文ずつ「」で表示し、読み上げを録って確かめ、ローカルのフォルダに保存する
            if isfield(app.Train, "fig") && isvalid(app.Train.fig), figure(app.Train.fig); return; end
            restore = app.opening(app.Btn.trainVoice);      % 開くまで「開いています…」(Windows では窓を開くのに数秒かかる)
            c = onCleanup(restore);
            % 読む文: セリフ、または組み込みの文 (設定［学習用の声で読む文］。資料が無くても録れる)
            T = vs.trainSentences(app.S, "ja");
            builtin = app.Cfg.trainText == "builtin" || (app.Cfg.trainText == "auto" && height(T) == 0);
            if builtin, T = vs.builtinSentences("ja"); end
            if height(T) == 0, app.log(tr("読む文がありません (セリフを書いてください)。")); return; end
            D = app.D; if ismember("lang", D.Properties.VariableNames), D = D(D.lang == "" | D.lang == "ja", :); end
            T.read = arrayfun(@(t) slc.applyDict(t, D), T.text);    % 学習の一覧には読みを書く (VoicedSlide → ボイスドスライド)
            [~, name] = fileparts(app.Cfg.pdfFile); if strlength(name) == 0, name = "lecturer"; end
            if builtin, name = "builtin"; end                       % 組み込みの文は資料によらない保存先 (文の番号 = ファイルの番号)
            [d, synced] = vs.trainVoiceDir(name);
            if synced
                app.log(tr("注意: 学習用の声の保存先が同期フォルダの中です。PC の外に出さないため、別の場所にしてください: ") + d);
            end
            f = uifigure(Name=tr("学習用の声を録る (VoicedSlide)"), Position=[60 40 1280 860], Icon=logoFile(), Visible="off");
            theme(f, app.Cfg.theme);
            g = uigridlayout(f, [4 1], RowHeight={"fit", "1x", 34, 84}, Padding=10, RowSpacing=8);
            head = uigridlayout(g, [5 7], ColumnWidth={"1x", 120, 90, 90, 150, 150, 90}, RowHeight={"fit", "fit", "fit", "fit", "fit"}, Padding=0, RowSpacing=4);
            hT = uilabel(head, Text="", FontSize=15, FontWeight="bold", WordWrap="on");   % 長い題は折り返す (右のボタンが 6 つある)
            hT.Layout.Column = 1;
            b0 = uibutton(head, Text=tr("書き出す (暗号化)…"), ButtonPushedFcn=@(~, ~) app.trainExport(), ...
                Tooltip=tr("録った声を合言葉で暗号化して 1 つのファイル (.s2vtrain) にまとめます。別の PC で学習するときに、USB メモリなどで運びます (クラウドの同期フォルダには書き出せません)"));
            b3 = uibutton(head, Text=tr("取り込む…"), ButtonPushedFcn=@(~, ~) app.trainImport(), ...
                Tooltip=tr("別の PC で書き出したファイル (.s2vtrain。前の版の zip も) を、この PC の保存先に取り込みます"));
            b1 = uibutton(head, Text=tr("保存先を開く"), ButtonPushedFcn=@(~, ~) openFolder(app.Train.dir));
            b4 = uibutton(head, Text=tr("録った声をすべて消す…"), ButtonPushedFcn=@(~, ~) app.trainClearAll(), ...
                Tooltip=tr("この保存先に録った声をすべて消して、1 文目から録り直せるようにします (確かめてから消します。元に戻せません)"));
            b5 = uibutton(head, Text=tr("この声で学習する…"), FontWeight="bold", ButtonPushedFcn=@(~, ~) app.trainLearn(), ...
                Tooltip=tr("録った声で、自分の声の音声合成 (Style-Bert-VITS2) を学習します。NVIDIA の GPU のある PC で 20〜40 分。学習の間もアプリは使えます"));
            b2 = uibutton(head, Text=tr("閉じる"), ButtonPushedFcn=@(~, ~) close(f));
            b0.Layout.Row = [1 2]; b3.Layout.Row = [1 2]; b1.Layout.Row = [1 2]; b4.Layout.Row = [1 2]; b5.Layout.Row = [1 2]; b2.Layout.Row = [1 2];
            hD = uilabel(head, Text=tr("保存先 (この PC の中だけ。外に出しません): ") + d, Tag="muted", FontSize=11);
            hD.Layout.Row = 2; hD.Layout.Column = 1;
            pn = privacyNotice(head);                         % 外に出さないことと、外部のツールを使うときの注意
            pn.Layout.Row = 3; pn.Layout.Column = [1 7];
            styleNotice(f, slc.uiTheme(app.Fig.Theme.BaseColorStyle));
            % 最後のマイクのテストの結果 (使ったマイク・印・時刻)。テストしていないかマイクを変えたら、先にテストを勧める
            micInfo = uilabel(head, Text="", WordWrap="on", FontWeight="bold");
            micInfo.Layout.Row = 4; micInfo.Layout.Column = [1 6];
            bm = uibutton(head, Text=tr("マイクのテスト"), ButtonPushedFcn=@(~, ~) app.onMicTest());
            bm.Layout.Row = 4; bm.Layout.Column = 7;
            % 声の学習の進み具合 (学習していないときは何も出さない)。右のボタンは「学習を止める」か「このモデルを使う」
            jobInfo = uilabel(head, Text="", WordWrap="on", FontWeight="bold", Tag="section");
            jobInfo.Layout.Row = 5; jobInfo.Layout.Column = [1 5];
            jobBtn = uibutton(head, Text="", Visible="off", ButtonPushedFcn=@(~, ~) app.trainJobAction());
            jobBtn.Layout.Row = 5; jobBtn.Layout.Column = [6 7];
            % 左: スライド (大きく)。右: 状態 / 読むセリフ (大きな太字) / 録音中の表示 / 結果 (表示はセリフの下なので、スライドは小さくならない)
            mid = uigridlayout(g, [1 2], ColumnWidth={"1.15x", "1x"}, Padding=0, ColumnSpacing=16);
            im = uiimage(mid, ScaleMethod="fit");
            right = uigridlayout(mid, [5 1], RowHeight={"fit", 60, "1x", 0, "fit"}, Padding=0, RowSpacing=6);
            where = uilabel(right, Text="", Tag="muted");
            status = uilabel(right, Text="", FontSize=34, FontWeight="bold", HorizontalAlignment="center", Tag="section");
            line = uilabel(right, Text="", FontSize=32, FontWeight="bold", WordWrap="on", VerticalAlignment="center");
            result = uilabel(right, Text="", WordWrap="on", Tag="muted"); result.Layout.Row = 5;
            btns = uigridlayout(g, [1 8], ColumnWidth={80, 120, 90, 80, 80, "1x", 200, 1}, Padding=0, ColumnSpacing=8);
            btns.Layout.Row = 3;
            uibutton(btns, Text=tr("◀ 前"), ButtonPushedFcn=@(~, ~) app.trainGo(-1));
            rb = uibutton(btns, Text=tr("● 録る"), Tag="rec", FontWeight="bold", ButtonPushedFcn=@(~, ~) app.trainRecord());
            recLook(rb, slc.uiTheme(app.Fig.Theme.BaseColorStyle), false);   % 録音のボタンは赤
            pb = uibutton(btns, Text=tr("▶ 聞く"), ButtonPushedFcn=@(~, ~) app.trainPlay());
            uibutton(btns, Text=tr("次 ▶"), ButtonPushedFcn=@(~, ~) app.trainGo(1));
            uibutton(btns, Text=tr("飛ばす"), ButtonPushedFcn=@(~, ~) app.trainGo(1));
            mg = uigridlayout(btns, [1 2], ColumnWidth={"fit", "1x"}, Padding=[16 0 0 0], ColumnSpacing=6);   % マイクを選ぶ
            uilabel(mg, Text=tr("マイク"), FontWeight="bold");
            app.micDropdown(mg);
            adv = uicheckbox(btns, Text=tr("うまく録れたら次の文へ"), Value=true);
            tips = uitextarea(g, Editable="off", FontSize=11, Value=[ ...
                tr("・［● 録る］を押すと、合図の音のあとにすぐ録り始めます。急がずに、一息ついてから読み始めてかまいません。ボタンはクリックするか、キーボードのスペースキーで押せます"); ...
                tr("・「」の中のセリフを、ふだんの講義の声で、文の終わりまで言い切って読みます。読み終えたら 1 秒ほど黙ると自動で止まります。読み間違えたときは［■ 止める］で止めて録り直します (途中で止めた声は保存しません)"); ...
                tr("・録るたびに、音割れ・声の大きさ・話し終えた後の間・書き起こし (PC の中の Whisper) を確かめます。× のときは録り直してください"); ...
                tr("・まず 50 文 (4〜5 分) 録ったら、［この声で学習する…］で自分の声の音声合成を学習します (NVIDIA の GPU のある PC で 20〜40 分)。足りなければ録り足して学習し直します"); ...
                tr("・録る前に、本体の［マイクのテスト］でマイクを確かめてください (雑音を消すマイクや雑音の大きい部屋の声は、学習に向きません)")]);
            tips.Layout.Row = 4;
            M = app.makeMeter(right, 4, "below");
            right.RowHeight{4} = 160; M.keep = true;      % 録音の表示の場所を取っておく (録り始めにセリフが動かない)
            app.meterIdle(M);
            app.Train = struct(fig=f, T=T, i=1, dir=d, rec=[], x=[], fs=48000, head=hT, img=im, where=where, line=line, ...
                status=status, result=result, recBtn=rb, playBtn=pb, adv=adv, meter=M, mainMeter=app.Meter, ...
                mic=micInfo, phase="idle", skip=false, cancel=false, learnBtn=b5, jobInfo=jobInfo, jobBtn=jobBtn);
            f.KeyPressFcn = @(~, e) app.trainKey(e);
            f.CloseRequestFcn = @(~, ~) app.trainClose();
            % 前に録った文から続ける (保存先にある文の次)
            done = app.trainDone();
            % 録る順: 録ってある文 → 学習に効く文 (です・ます終わり、音の種類が広い、長すぎない) で「まず録る文」50 →
            % 残りは「追加で録る文」(全部の文を録るのは多すぎるので)。
            % ファイルの番号は文の番号のまま (順番だけ変える)
            app.Train.goal = min(50, height(T));
            app.Train.order = vs.trainOrder(T.read, done, app.Train.goal);
            app.Train.pos = find(~done(app.Train.order), 1);
            if isempty(app.Train.pos), app.Train.pos = 1; end
            app.Train.i = app.Train.order(app.Train.pos);
            app.trainShow();
            app.trainMicInfo();
            if isempty(app.TrainJob)                       % アプリを開き直した後も前の学習を出す
                app.TrainJob = vs.trainLastJob(app.Cfg);
                if ~isempty(app.TrainJob) && ~isfile(app.TrainJob.done), app.trainJobWatch(); end
            end
            app.trainJobShow();
            f.Visible = "on";                              % 部品をそろえてから見せる
            app.log(sprintf(tr("学習用の声を録る窓を開きました (読む文 %d、録った文 %d)。保存先: %s"), height(T), nnz(done), d));
        end

        function done = trainDone(app)
            % 保存先に同じ文が録ってあるか (NNNN.txt の文が今の文と同じ)
            T = app.Train.T; done = false(height(T), 1);
            for i = 1:height(T)
                t = fullfile(app.Train.dir, sprintf("%04d.txt", i));
                if isfile(t), done(i) = strtrim(join(readlines(t, Encoding="UTF-8"), "")) == T.read(i); end
            end
        end

        function trainShow(app)
            % 今の文を「」で囲んで大きく出し、そのスライドの画像と、集めた分数を出す
            Tr = app.Train; T = Tr.T; i = Tr.i;
            [~, minutes] = vs.trainSave(Tr.dir);
            done = app.trainDone();
            % 終わりが見えるように、目安 (まず 50 文 = 4〜5 分。講義の録音で学習した声に足して、文の終わりが落ちるのを直す)
            % に対する数を出す
            goal = Tr.goal; first = Tr.order(1:goal);
            n1 = nnz(done(first)); extra = Tr.order(goal + 1:end);
            if n1 < goal
                Tr.head.Text = sprintf(tr("学習用の声を録る  ―  まず録る文: 録ってある %d / %d 文、集めた声 %.1f 分"), n1, goal, minutes);
            else
                Tr.head.Text = sprintf(tr("学習用の声を録る  ―  %d 文録れました。学習に使えます。続けて録ると良くなります (追加で録る文: 残り %d 文)、集めた声 %.1f 分"), ...
                    goal, nnz(~done(extra)), minutes);
            end
            if Tr.pos <= goal, grp = sprintf(tr("まず録る文 %d / %d"), Tr.pos, goal);
            else, grp = sprintf(tr("追加で録る文 %d / %d"), Tr.pos - goal, numel(extra));
            end
            if T.slide(i) > 0, src = sprintf(tr("スライド %d"), T.slide(i)); else, src = tr("組み込みの文"); end
            Tr.where.Text = sprintf(tr("%s ・ %s%s"), grp, src, ternary(done(i), tr("  ・  録ってあります (録り直すと置き換えます)"), ""));
            Tr.line.Text = sentenceText(T.text(i));
            Tr.status.Text = "";
            if T.slide(i) > 0 && T.slide(i) <= numel(app.Imgs) && isfile(app.Imgs(T.slide(i))), Tr.img.ImageSource = app.Imgs(T.slide(i));
            elseif T.slide(i) == 0, Tr.img.ImageSource = logoFile();      % 組み込みの文にはスライドが無い
            end
            Tr.result.Text = "";
            Tr.playBtn.Enable = ternary(done(i), "on", "off");
        end

        function trainClearAll(app)
            % 保存先の録った声をすべて消して、1 文目 (まず録る文の始め) から録れるようにする。確かめてから (元に戻せない)
            Tr = app.Train;
            if (~isempty(Tr.rec) && isrecording(Tr.rec)) || Tr.phase ~= "idle", return; end
            n = nnz(app.trainDone());
            files = dir(fullfile(Tr.dir, "*.wav"));
            files = files(~cellfun(@isempty, regexp({files.name}, '^\d{4}\.wav$')));
            if isempty(files)
                Tr.result.Text = tr("消す声はありません (まだ録っていません)。"); return
            end
            msg = sprintf(tr("この保存先に録った声 %d 個 (今の文に合うもの %d 個) をすべて消します。元に戻せません。消したあとは 1 文目から録ります。\n保存先: %s"), numel(files), n, Tr.dir);
            a = uiconfirm(Tr.fig, msg, tr("録った声をすべて消す"), Options=[tr("消す"), tr("やめる")], ...
                DefaultOption=2, CancelOption=2, Icon="warning");
            figure(Tr.fig);
            if a ~= tr("消す"), return; end
            app.stopAudio();
            k = vs.trainClear(Tr.dir);
            app.Train.x = [];
            app.Train.order = vs.trainOrder(Tr.T.read, false(height(Tr.T), 1), Tr.goal);   % 録る順も作り直す
            app.Train.pos = 1; app.Train.i = app.Train.order(1);
            app.trainShow();
            app.Train.result.Text = sprintf(tr("録った声 %d 個を消しました。1 文目から録ります。"), k);
            app.log(sprintf(tr("学習用の声: 録った声 %d 個を消しました: %s"), k, Tr.dir));
            giveFocus(Tr.fig, Tr.recBtn);
        end

        function trainLearn(app)
            % 録った声で Style-Bert-VITS2 を学習する: 確かめ (GPU・Style-Bert-VITS2・声の数) → 名前と周回数 → 裏で始める
            % (前はコマンドで tools/sbv2_train.py を動かしていた)
            Tr = app.Train;
            if (~isempty(Tr.rec) && isrecording(Tr.rec)) || Tr.phase ~= "idle", return; end
            if ~isempty(app.TrainJob) && ismember(vs.trainStatus(app.TrainJob).state, ["prep", "train"])
                uialert(Tr.fig, sprintf(tr("「%s」を学習しています。終わるか止めてから始めてください。"), app.TrainJob.name), tr("声の学習"), Icon="info");
                return
            end
            [list, minutes] = vs.trainSave(Tr.dir);
            n = nnz(strlength(readlines(list, Encoding="UTF-8")) > 0);
            if n == 0
                uialert(Tr.fig, tr("まだ声を録っていません。［● 録る］で録るか、［取り込む…］で取り込んでから学習します。"), tr("声の学習"), Icon="info");
                return
            end
            root = slc.findSbv2(app.Cfg);
            if strlength(root) == 0
                uialert(Tr.fig, tr("この PC には Style-Bert-VITS2 (学習と読み上げのツール) が入っていません。マニュアルの「講師の声で学習した日本語向けの音声」を見て入れるか、［書き出す (暗号化)…］で入っている PC に運んで学習してください。"), ...
                    tr("声の学習"), Icon="warning");
                return
            end
            [gpu, gpuName] = vs.hasCudaGpu();
            if ~gpu
                a = uiconfirm(Tr.fig, tr("この PC には NVIDIA の GPU が見つかりません。GPU が無いと、学習に何十時間もかかります。") + ...
                    tr("［書き出す (暗号化)…］で、GPU のある PC に運んで学習するのを勧めます。"), tr("声の学習"), ...
                    Options=[tr("やめる"), tr("それでも学習する")], DefaultOption=1, CancelOption=1, Icon="warning");
                figure(Tr.fig);
                if a ~= tr("それでも学習する"), return; end
            end
            if n < 20
                a = uiconfirm(Tr.fig, sprintf(tr("録った声が %d 個 (%.1f 分) と少ないので、声が不安定になるかもしれません (目安はまず 50 文)。このまま学習しますか？"), n, minutes), ...
                    tr("声の学習"), Options=[tr("学習する"), tr("やめる")], DefaultOption=2, CancelOption=2, Icon="warning");
                figure(Tr.fig);
                if a ~= tr("学習する"), return; end
            end
            [~, folder] = fileparts(Tr.dir);
            base = regexprep(folder, '[^A-Za-z0-9_-]', ""); if strlength(base) == 0, base = "voice"; end
            name = base + "_" + string(datetime("now", Format="yyyyMMdd_HHmm"));
            epochs = min(1000, max(100, round(4000 * 4 / n / 10) * 10));   % 約 4000 ステップ (バッチ 4)
            [ok, name, epochs] = app.trainLearnDialog(name, epochs, n, minutes, ternary(gpu, gpuName, ""));
            figure(Tr.fig);
            if ~ok, return; end
            try
                app.TrainJob = vs.trainStart(list, name, epochs, app.Cfg);
            catch err
                uialert(Tr.fig, err.message, tr("声の学習"), Icon="error");
                return
            end
            app.log(sprintf(tr("声の学習を始めました: %s (声 %d 個・%.1f 分、%d 周)。学習の間もアプリは使えます。"), name, n, minutes, epochs));
            app.trainJobWatch();
            app.trainJobShow();
        end

        function trainJobWatch(app)
            % 学習の進み具合を 5 秒ごとに見る
            if isempty(app.TrainTimer) || ~isvalid(app.TrainTimer)
                app.TrainTimer = timer(Period=5, ExecutionMode="fixedSpacing", BusyMode="drop", TimerFcn=@(~, ~) app.trainJobTick());
            end
            if app.TrainTimer.Running == "off", start(app.TrainTimer); end
        end

        function [ok, name, epochs] = trainLearnDialog(app, name, epochs, n, minutes, gpuName)
            % 学習のモデルの名前と周回数を決める小さな窓 (かかる時間の目安も出す)
            ok = false;
            d = uifigure(Name=tr("声の学習"), Position=[200 200 560 330], WindowStyle="modal", Icon=logoFile());
            theme(d, app.Cfg.theme);
            g = uigridlayout(d, [6 2], ColumnWidth={150, "1x"}, RowHeight={"fit", 30, 30, "fit", "1x", 34}, Padding=14, RowSpacing=10);
            t = uilabel(g, Text=sprintf(tr("録った声 %d 個 (%.1f 分) で、自分の声の音声合成 (Style-Bert-VITS2) を学習します。"), n, minutes), WordWrap="on", FontWeight="bold");
            t.Layout.Column = [1 2];
            uilabel(g, Text=tr("モデルの名前"));
            ed = uieditfield(g, Value=name, Tooltip=tr("英数字と _ - だけ。同じ名前のモデルがあると始められません"));
            uilabel(g, Text=tr("学習の周回数"));
            sp = uispinner(g, Value=epochs, Limits=[50 2000], Step=50, RoundFractionalValues="on", ...
                Tooltip=tr("多いほど長くかかります。既定は声の数から約 4000 ステップになるように決めます"));
            est = uilabel(g, Text="", WordWrap="on", Tag="muted"); est.Layout.Column = [1 2];
            note = uilabel(g, WordWrap="on", Tag="muted", Text=[ ...
                tr("・学習はアプリとは別に、裏で進みます。学習の間もアプリは使えます。窓を閉じても続きます。"); ...
                tr("・学習した声のモデルは本人の声なので、この PC の中だけに置き、公開・共有しません。"); ...
                tr("・終わったら、この窓の［このモデルを使う］で、読み上げに使えるようにします。")]);
            note.Layout.Column = [1 2];
            bg = uigridlayout(g, [1 3], ColumnWidth={"1x", 140, 100}, Padding=0); bg.Layout.Column = [1 2];
            uilabel(bg, Text="");
            uibutton(bg, Text=tr("学習を始める"), FontWeight="bold", ButtonPushedFcn=@(~, ~) done(true));
            uibutton(bg, Text=tr("やめる"), ButtonPushedFcn=@(~, ~) done(false));
            d.CloseRequestFcn = @(~, ~) done(false);
            sp.ValueChangedFcn = @(~, ~) estimate();
            estimate();
            uiwait(d);
            function estimate()
                steps = sp.Value * ceil(n / 4);
                est.Text = sprintf(tr("約 %d ステップ。かかる時間の目安: %d 分 (%s)"), steps, ceil(steps / 3.2 / 60) + 2, ...
                    ternary(strlength(gpuName) > 0, gpuName, tr("GPU なし。何十倍もかかります")));
            end
            function done(go)
                if go
                    if isempty(regexp(ed.Value, '^[A-Za-z0-9_-]+$', "once"))
                        uialert(d, tr("モデルの名前は、英数字と _ - だけにしてください"), tr("声の学習")); return
                    end
                    ok = true; name = string(ed.Value); epochs = sp.Value;
                end
                delete(d);
            end
        end

        function trainJobTick(app)
            % 5 秒ごと: 学習の進み具合を窓に出し、終わったらログに書いてタイマーを止める
            try
                if isempty(app.TrainJob), stop(app.TrainTimer); return; end
                s = vs.trainStatus(app.TrainJob);
                app.trainJobShow(s);
                if ismember(s.state, ["done", "failed", "stopped"])
                    stop(app.TrainTimer);
                    switch s.state
                        case "done", app.log(sprintf(tr("声の学習が終わりました: %s (%s)。学習用の声の窓の［このモデルを使う］で読み上げに使えます。"), app.TrainJob.name, s.model));
                        case "failed", app.log(sprintf(tr("声の学習が失敗しました: %s (%s)"), app.TrainJob.name, s.message));
                        otherwise, app.log(sprintf(tr("声の学習が止まりました: %s"), app.TrainJob.name));
                    end
                end
            catch err
                app.log(tr("声の学習の進み具合を読めませんでした: ") + err.message);
            end
        end

        function trainJobShow(app, s)
            % 学習用の声の窓の、学習の進み具合の行とボタン
            if ~isfield(app.Train, "fig") || ~isvalid(app.Train.fig), return; end
            Tr = app.Train;
            if isempty(app.TrainJob), Tr.jobInfo.Text = ""; Tr.jobBtn.Visible = "off"; return; end
            if nargin < 2, s = vs.trainStatus(app.TrainJob); end
            nm = app.TrainJob.name;
            switch s.state
                case "prep"
                    Tr.jobInfo.Text = sprintf(tr("⏳ 声の学習 (%s): 準備しています (声を整えて、文の読みを調べています)…"), nm);
                    Tr.jobBtn.Text = tr("学習を止める"); Tr.jobBtn.Visible = "on";
                case "train"
                    Tr.jobInfo.Text = sprintf(tr("⏳ 声の学習 (%s): %d / %d ステップ (%d%%)・残りおよそ %s"), nm, s.step, s.total, floor(100 * s.step / max(1, s.total)), s.eta);
                    Tr.jobBtn.Text = tr("学習を止める"); Tr.jobBtn.Visible = "on";
                case "done"
                    Tr.jobInfo.Text = sprintf(tr("✓ 声の学習が終わりました (%s)。［このモデルを使う］で、読み上げ (音声合成) をこの声にします。"), nm);
                    Tr.jobBtn.Text = tr("このモデルを使う"); Tr.jobBtn.Visible = "on";
                case "failed"
                    Tr.jobInfo.Text = sprintf(tr("× 声の学習が失敗しました (%s): %s"), nm, s.message);
                    Tr.jobBtn.Visible = "off";
                otherwise
                    Tr.jobInfo.Text = sprintf(tr("声の学習を止めました (%s)。"), nm);
                    Tr.jobBtn.Visible = "off";
            end
        end

        function trainJobAction(app)
            % 学習の行のボタン: 学習中なら止める (確かめてから)、終わっていればそのモデルを読み上げに使う
            Tr = app.Train; job = app.TrainJob;
            if isempty(job), return; end
            s = vs.trainStatus(job);
            if ismember(s.state, ["prep", "train"])
                a = uiconfirm(Tr.fig, sprintf(tr("「%s」の学習を止めますか？ 途中までの学習は使えないので消します。"), job.name), tr("声の学習"), ...
                    Options=[tr("止める"), tr("続ける")], DefaultOption=2, CancelOption=2, Icon="warning");
                figure(Tr.fig);
                if a ~= tr("止める"), return; end
                vs.trainStop(job);
                app.trainJobTick();
            elseif s.state == "done"
                app.Cfg.sbv2Model = s.model;
                app.SettingFields.sbv2Model.Value = s.model;
                eng = app.SettingFields.ttsEngine;
                if app.Cfg.ttsEngine ~= "sbv2" && ismember("sbv2", string(eng.ItemsData))
                    eng.Value = "sbv2"; app.onSetting("ttsEngine", "sbv2");
                end
                app.Clips = [];                          % 次の［③ 音声生成］で新しい声で作り直す
                app.refreshSettingsVisibility(); app.updateEnables();
                app.log(sprintf(tr("読み上げの声を、学習したモデル「%s」にしました (設定の「Style-Bert-VITS2 のモデル」)。"), job.name));
                Tr.jobInfo.Text = sprintf(tr("✓ 読み上げの声を「%s」にしました。［③ 音声生成］か、スライドの［▶ 試聴］で聞けます。"), job.name);
                Tr.jobBtn.Visible = "off";
            end
        end

        function trainMicInfo(app)
            % 学習用の声の窓に、最後のマイクのテストの結果を出す。今のマイクでテストしていなければ、先にテストを勧める
            if ~isfield(app.Train, "fig") || ~isvalid(app.Train.fig), return; end
            L = app.LastMicTest; lbl = app.Train.mic;
            th = slc.uiTheme(app.Fig.Theme.BaseColorStyle);
            name = ternary(app.Cfg.micName == "", tr("システムの既定"), app.Cfg.micName);
            if isempty(L) || L.key ~= app.Cfg.micName
                lbl.Text = tr("マイク「") + name + tr("」は、まだマイクのテストをしていません。録る前に［マイクのテスト］で確かめてください (雑音を消すマイクや雑音の大きい部屋の声は、学習に向きません)");
                lbl.FontColor = th.ngText;
            else
                lbl.Text = tr("マイクのテスト (") + string(L.time, "HH:mm") + "、「" + name + "」): " + L.headline;
                lbl.FontColor = ternary(startsWith(L.headline, "×"), th.ngText, th.muted);
            end
        end

        function trainGo(app, step)
            if ~isempty(app.Train.rec) && isrecording(app.Train.rec), return; end
            if app.Train.phase ~= "idle", return; end      % 確かめている間・次の文へ移る間は動かさない
            app.Train.pos = min(max(1, app.Train.pos + step), numel(app.Train.order));
            app.Train.i = app.Train.order(app.Train.pos);
            app.trainShow();
        end

        function trainKey(app, e)
            switch e.Key
                case "space", app.trainRecord();
                case "rightarrow", app.trainGo(1);
                case "leftarrow", app.trainGo(-1);
            end
        end

        function trainRecord(app)
            % 録る / 止める。押すと合図の音を鳴らしてすぐ録り始める。話し終えて 1 秒たつと自動で止まる (最長 40 秒)。
            % 「3・2・1」は数えない (何十〜百文を続けて録るので、1 文ごとに 3 秒待つと急かされて声が硬くなる。
            % 押してから話し始めるまでの間は、前 0.2 秒を残して切るので困らない)
            Tr = app.Train;
            if ~isempty(Tr.rec) && isrecording(Tr.rec)      % 途中で止めた: 確かめず、保存しない
                app.Train.cancel = true; stop(Tr.rec); return
            end
            if Tr.phase == "check", return; end           % 確かめている間は録らない
            if Tr.phase == "wait", app.Train.skip = true; return; end   % 次の文へ移る間に押したら、待たずに次の文を録る
            if ~app.confirmMic(Tr.fig), return; end
            app.stopAudio();
            Tr.result.Text = "";
            cueSound(Tr.fs);                              % 合図の音 (鳴り終えてから録るので、録音には入らない)
            try
                rec = audiorecorder(Tr.fs, 16, 1, app.micId());
            catch err
                Tr.result.Text = tr("マイクを使えません: ") + err.message; return
            end
            app.Meter = Tr.meter;
            app.meterShow(true, Tr.fs);
            rec.TimerPeriod = 0.1;
            rec.TimerFcn = @(~, ~) app.trainTick();
            rec.StopFcn = @(~, ~) app.trainStopped();
            app.Train.rec = rec;
            Tr.recBtn.Text = tr("■ 止める");
            recLook(Tr.recBtn, slc.uiTheme(app.Fig.Theme.BaseColorStyle), true);
            Tr.status.Text = tr("🎙 どうぞ");
            Tr.result.Text = tr("読み終えたら 1 秒ほど黙ってください (自動で止まります)");
            record(rec);
        end

        function trainTick(app)
            % 表示を新しくし、話し終えて 1 秒の無音が続いたら止める
            rec = app.Train.rec;
            if isempty(rec) || ~isrecording(rec), return; end
            x = getaudiodata(rec, "int16");
            app.meterUpdate(x);
            fs = rec.SampleRate;
            [on, ~, ~, hop] = vs.voiceFrames(x, fs); nF = numel(on);   % 雑音が大きくても文の終わりを落としにくい 
            if nF < 20, return; end
            quiet = round(1.0 / 0.03);
            if numel(x) / fs > 40 || (nnz(on) > 10 && ~any(on(max(1, nF - quiet + 1):end)) && find(on, 1, "last") < nF - quiet)
                app.Train.status.Text = "";
                stop(rec);
                return
            end
            silent = nF - find(on, 1, "last");                % 話し終えてからの無音 (30 ms の数)
            if nnz(on) > 10 && silent > round(0.25 / 0.03)
                k = min(10, round(10 * silent / quiet));
                app.Train.status.Text = tr("🤫 止まります  ") + string(repmat(char(9646), 1, k)) + string(repmat(char(9647), 1, 10 - k));
            else
                app.Train.status.Text = tr("🎙 録っています");
            end
        end

        function trainStopped(app)
            % 止めたら: 前後の無音を整え (前 0.2 秒・後 0.5 秒を残す)、確かめて、良ければ保存する
            Tr = app.Train;
            if ~isfield(Tr, "fig") || ~isvalid(Tr.fig), return; end
            rec = Tr.rec; app.Train.rec = [];
            Tr.recBtn.Text = tr("● 録る"); recLook(Tr.recBtn, slc.uiTheme(app.Fig.Theme.BaseColorStyle), false);
            Tr.status.Text = "";
            x = getaudiodata(rec); fs = rec.SampleRate;
            app.meterUpdate(x);
            if Tr.cancel                                  % ［■ 止める］で途中で止めた: 書き起こしで確かめず、保存もしない
                app.Train.cancel = false;
                Tr.status.Text = tr("■ 止めました");
                Tr.result.Text = tr("途中で止めたので、確かめず、保存もしていません。［● 録る］で録り直します。");
                giveFocus(Tr.fig, Tr.recBtn);
                return
            end
            [on, ~, ~, hop] = vs.voiceFrames(x, fs);
            if numel(on) > 10
                if any(on)
                    a = max(1, (find(on, 1) - 1) * hop - round(0.2 * fs) + 1);
                    b = min(numel(x), find(on, 1, "last") * hop + round(0.5 * fs));
                    x = x(a:b);
                end
            end
            % 止めてから次の文へ移るまでの状態を大きく出す (次の文へ進むのが働いているか分かるように):
            % ⏳ 確かめています → ✓ 録れました・次の文へ (2 秒。［● 録る］・Space ですぐ次の文を録る) → ▶ 次の文
            app.Train.phase = "check"; Tr.recBtn.Enable = "off";
            Tr.status.Text = tr("⏳ 確かめています");
            Tr.result.Text = tr("確かめています (PC の中で書き起こします)…"); drawnow;
            r = vs.trainCheck(x, fs, Tr.T.read(Tr.i), app.Cfg);
            if ~isvalid(Tr.fig), return; end
            app.Train.phase = "idle"; Tr.recBtn.Enable = "on";
            app.Train.x = x;
            msg = join(r.lines, newline);
            if r.ok
                vs.trainSave(Tr.dir, Tr.i, x, fs, Tr.T.read(Tr.i));
                msg = msg + newline + tr("保存しました。");
                if Tr.adv.Value && Tr.pos < numel(Tr.order)
                    % 待つ 2 秒の間に次の文を出しておく (先に目を通せる)
                    app.Train.pos = Tr.pos + 1; app.Train.i = Tr.order(Tr.pos + 1);
                    app.trainShow();
                    if app.trainWait(msg), return; end
                    app.Train.status.Text = tr("▶ 次の文");
                    app.Train.result.Text = tr("前の文: ") + msg;
                    giveFocus(app.Train.fig, app.Train.recBtn);
                    if app.Train.skip, app.Train.skip = false; app.trainRecord(); end
                    return
                end
                app.trainShow();
                app.Train.status.Text = ternary(Tr.adv.Value, tr("✓ 録れました (最後の文です)"), tr("✓ 録れました"));
            else
                app.Train.status.Text = tr("× 録り直してください");
                msg = msg + newline + tr("この文は保存していません。上の直し方のとおりにしてから、［● 録る］で録り直してください。");
            end
            app.Train.result.Text = msg;
            giveFocus(app.Train.fig, app.Train.recBtn);      % Space で次を録れるように (書き起こしの間に入力先が外れる)
        end

        function closed = trainWait(app, msg)
            % 次の文を出したまま 2 秒待つ (読む準備の間)。残りを ▮ で出す。［● 録る］・Space を押せば待たずに録る (skip)
            Tr = app.Train; sec = 2; n = 8;
            app.Train.phase = "wait"; app.Train.skip = false;
            Tr.result.Text = tr("前の文: ") + msg + newline + tr("次の文に目を通してください。［● 録る］(スペースキー) を押すと、すぐ録り始めます。");
            giveFocus(Tr.fig, Tr.recBtn);
            t0 = tic; closed = false;
            while toc(t0) < sec && ~app.Train.skip
                k = min(n, floor(n * toc(t0) / sec));
                Tr.status.Text = tr("✓ 録れました → 次の文へ  ") + string(repmat(char(9646), 1, n - k)) + string(repmat(char(9647), 1, k));
                pause(0.1);
                if ~isvalid(Tr.fig), closed = true; return; end
            end
            app.Train.phase = "idle";
        end

        function onAskHelp(app)
            % ヘルプ・アシスト (SlideCore の slc.helpWindow。マニュアル MANUAL.md をもとに答える)
            f = fullfile(vs.appRoot(), "MANUAL.md");
            if ~isfile(f), app.log(tr("マニュアル (MANUAL.md) が見つかりません: ") + f); return; end
            slc.helpWindow(f, App="VoicedSlide", Cfg=app.Cfg, Lang=slc.uiLang());
        end

        function trainExport(app)
            % 録った声を合言葉で暗号化して 1 つのファイルにまとめる (USB メモリなどへ。同期フォルダは断る)
            Tr = app.Train;
            [~, name] = fileparts(Tr.dir);
            start = fullfile(vs.exportStartDir(), "voice_train_" + name + ".s2vtrain");   % USB メモリがあればそこから
            [file, folder] = uiputfile("*.s2vtrain", tr("学習用の声を書き出す (USB メモリなど。クラウドの同期フォルダは避けてください)"), start);
            figure(Tr.fig);
            if isequal(file, 0), return; end
            out = string(fullfile(folder, file));
            pass = slc.askPassphrase(Tr.fig, tr("書き出す声を暗号化する合言葉を決めてください。取り込むときに要ります (忘れると取り込めません)。ファイルとは別の手段で覚えておいてください。"), ...
                Confirm=true, Title=tr("学習用の声の書き出し"));
            figure(Tr.fig);
            if strlength(pass) == 0, return; end
            try
                if vs.isNetworkPath(out)
                    ans_ = uiconfirm(Tr.fig, tr("ネットワークのドライブ (NAS・共有フォルダ) に書き出そうとしています。") + ...
                        tr("ほかの人が見られない場所ですか？ 運び終えたら消してください。"), tr("学習用の声の書き出し"), ...
                        Options=[tr("書き出す"), tr("やめる")], DefaultOption=2, CancelOption=2, Icon="warning");
                    if ans_ ~= tr("書き出す"), return; end
                    n = vs.trainExport(Tr.dir, out, allowNetwork=true, Passphrase=pass);
                else
                    n = vs.trainExport(Tr.dir, out, Passphrase=pass);
                end
                Tr.result.Text = sprintf(tr("声 %d 個を合言葉で暗号化して書き出しました: %s\n別の PC では、この窓の［取り込む…］で合言葉を入れて取り込みます。運び終えたら、途中のコピーは消してください。"), n, out);
            catch err
                Tr.result.Text = tr("書き出せませんでした: ") + err.message;
            end
        end

        function trainImport(app)
            % 別の PC で書き出したファイル (暗号化した .s2vtrain、前の版の zip) を、この PC の保存先に取り込む
            Tr = app.Train;
            [file, folder] = uigetfile({'*.s2vtrain;*.zip', char(tr("学習用の声 (.s2vtrain・.zip)"))}, tr("取り込む学習用の声 (書き出したファイル)"));
            figure(Tr.fig);
            if isequal(file, 0), return; end
            [~, name] = fileparts(Tr.dir);
            f = string(fullfile(folder, file));
            pass = "";
            if vs.trainImport(f)
                pass = slc.askPassphrase(Tr.fig, tr("書き出したときの合言葉を入れてください。"), Title=tr("学習用の声の取り込み"));
                figure(Tr.fig);
                if strlength(pass) == 0, return; end
            end
            % 取り込めたか・何個か・今の文に合うかを、大きな字と知らせの窓で (取り込まれたかが分かるように)
            before = string({dir(fullfile(Tr.dir, "*.wav")).name});
            Tr.status.Text = tr("⏳ 取り込んでいます"); Tr.result.Text = ""; drawnow;
            try
                [d, n, got] = vs.trainImport(f, name, Passphrase=pass);
            catch err
                Tr.status.Text = tr("× 取り込めませんでした");
                Tr.result.Text = tr("取り込めませんでした: ") + err.message;
                return
            end
            done = app.trainDone();
            app.Train.order = vs.trainOrder(Tr.T.read, done, Tr.goal);   % 録ってある文が変わったので、録る順と次の文を作り直す
            app.Train.pos = find(~done(app.Train.order), 1);
            if isempty(app.Train.pos), app.Train.pos = 1; end
            app.Train.i = app.Train.order(app.Train.pos);
            app.trainShow();
            [~, minutes] = vs.trainSave(d);
            nRep = nnz(ismember(got, before));
            match = nnz(done(ismember(compose("%04d.wav", (1:height(Tr.T))'), got)));
            if isempty(got)
                head = tr("× 声が入っていませんでした");
                msg = tr("選んだファイルに声 (NNNN.wav) がありませんでした。書き出したファイルか確かめてください。");
            else
                head = sprintf(tr("✓ 声を %d 個取り込みました"), numel(got));
                msg = sprintf(tr("声 %d 個を取り込みました (新しく %d 個、同じ番号を置き換え %d 個)。\nこの保存先の声は合わせて %d 個、%.1f 分。今の文に合う声は %d 個です。"), ...
                    numel(got), numel(got) - nRep, nRep, n, minutes, nnz(done));
                if match < numel(got)
                    msg = msg + newline + sprintf(tr("取り込んだ声のうち %d 個は、今の文と合いません (別の資料・前のセリフで録った声)。学習の一覧には入りますが、この窓では「録ってある」になりません。"), numel(got) - match);
                end
            end
            app.Train.status.Text = head;
            app.Train.result.Text = msg + newline + tr("保存先: ") + d;
            app.log(tr("学習用の声: ") + head + " (" + f + " → " + d + ")");
            uialert(Tr.fig, msg, tr("学習用の声の取り込み"), Icon=ternary(isempty(got), "warning", "success"));
        end

        function trainPlay(app)
            % 今の文の、保存してある声を聞く
            w = fullfile(app.Train.dir, sprintf("%04d.wav", app.Train.i));
            if ~isfile(w), return; end
            [y, fs] = audioread(w);
            app.Player = audioplayer(y, fs); play(app.Player);
            [snd, why] = vs.hasSoundOutput();
            if ~snd, app.Train.result.Text = tr("注意: ") + why + tr("。この PC では聞こえません (録った声は保存してあります)。"); end
        end

        function trainClose(app)
            Tr = app.Train;
            if ~isempty(Tr.rec) && isrecording(Tr.rec), Tr.rec.StopFcn = []; stop(Tr.rec); end
            [list, minutes] = vs.trainSave(Tr.dir);
            app.Meter = Tr.mainMeter;
            delete(Tr.fig);
            app.Train = struct();
            app.log(sprintf(tr("学習用の声: 集めた声 %.1f 分。学習の一覧: %s (tools/sbv2_train.py --list に渡します)"), minutes, list));
        end

        function stopRecording(app)
            rec = app.Recorder; k = app.RecSlide;
            app.Recorder = [];
            rec.TimerFcn = [];
            app.ClickLabel.FontColor = slc.uiTheme(app.Fig.Theme.BaseColorStyle).muted;
            clipped = isfield(app.Meter, "clipped") && app.Meter.clipped;
            app.meterShow(false);
            delete(findobj(app.Axes, Tag="mark"));      % 録音中のクリックの番号付きの印は、保存したら消す
            app.RecButton.Text = tr("● 録音"); recLook(app.RecButton, slc.uiTheme(app.Fig.Theme.BaseColorStyle), false);
            c = onCleanup(@() app.updateEnables());
            stop(rec);
            x = getaudiodata(rec);
            if numel(x) < 0.3 * rec.SampleRate
                app.log(sprintf(tr("スライド %d: 録音が短すぎるので保存しませんでした。"), k)); return
            end
            f = vs.writeTake(app.Cfg, k, x, rec.SampleRate, app.RecClicks);
            app.Clips = [];
            app.ClickLabel.Text = "";
            app.log(sprintf(tr("スライド %d の吹き込みを保存しました (%s、ポインタ %d 回): %s"), k, ...
                fmtSec(numel(x) / rec.SampleRate), size(app.RecClicks, 1), f.wav));
            if clipped || any(abs(x) >= 0.99)
                app.log(sprintf(tr("  注意: スライド %d の吹き込みに音割れがあります。入力の音量を下げて録り直すことを勧めます。"), k));
            end
            app.refreshList();
        end
    end
end

%% ===== ローカル関数 =====
function setLogo(h, th)
% ロゴの文字は暗い色なので、ダークのときだけ明るい下地を敷く
if isempty(h), return; end
if isempty(th.logoBg)
    set(h, BackgroundColorMode="auto");
else
    set(h, BackgroundColor=th.logoBg);
end
end

function m = specMap(base, dark)
% スペクトログラムの配色: 暗い色 → テーマの緑 → 明るい黄 (ダークでもライトでも見やすく)
bg = [0.06 0.09 0.12]; if ~dark, bg = [0.10 0.13 0.20]; end
k = [bg; base * 0.7 + bg * 0.3; base; [0.62 0.86 0.45]; [1.00 0.96 0.62]];
m = interp1(linspace(0, 1, size(k, 1)), k, linspace(0, 1, 256));
end

function openFolder(d)
% フォルダを OS のファイルの画面で開く
if ispc, winopen(d); elseif ismac, system(sprintf('open "%s"', d)); else, system(sprintf('xdg-open "%s" &', d)); end
end

function ok = countdown(lbl, cancelled)
% 「3・2・1」と大きく数える (1 秒ずつ)。cancelled() が true になったら false を返す
ok = false;
for k = 3:-1:1
    lbl.Text = string(k);
    t0 = tic;
    while toc(t0) < 1
        if cancelled(), lbl.Text = ""; return; end
        pause(0.05);
    end
end
ok = true;
end

function cueSound(fs)
% 録り始めの合図 (1 kHz・0.15 秒)。鳴り終えてから返るので、録音には入らない
n = round(0.15 * fs);
playblocking(audioplayer(0.3 * sin(2 * pi * 1000 * (0:n - 1)' / fs) .* hann(n), fs));
end

function t = sentenceText(lines)
% 読むセリフを「」で囲む。文が 2 つ以上なら空行で間を空ける (字の大きさ・太さはラベルの側で 28 pt・太字)
lines = string(lines); lines = lines(strlength(lines) > 0);
if isempty(lines), t = ""; return; end
t = join("「" + lines + "」", newline + newline);
end

function c = micOptions()
% 設定の「マイク」の選択肢 (slc.micDevices。保存するのは機器の名前、システムの既定は "")
[names, ~, keys] = slc.micDevices();
c = {names, keys};
end

function S = resizeScript(S, n)
% セリフ table をスライド枚数 n に合わせる (足りない分は空、多い分は切り捨て)
if height(S) < n
    E = slc.emptyScript(n);
    E(1:height(S), :) = S;
    S = E;
else
    S = S(1:n, :);
end
end

function progress(dlg, k, n, what)
dlg.Value = (k - 1) / n;
dlg.Message = sprintf("%s: %d / %d", what, k, n);
end

function s = fmtSec(t)
s = sprintf("%d:%04.1f", floor(t / 60), mod(t, 60));
end

function f = logoFile()
% MSIP Lab のロゴ (resources/logomsiplab.png)
f = fullfile(vs.appRoot(), "resources", "logomsiplab.png");
end

function openDoc(f)
% 文書を開く。単独アプリには MATLAB のエディタが無いので、OS の既定のアプリで開く
if ~isdeployed, open(f); return; end
if ispc, winopen(f); elseif ismac, system(sprintf('open "%s"', f)); else, system(sprintf('xdg-open "%s" >/dev/null 2>&1 &', f)); end
end

function [short, tip] = settingCaption(caption)
% 設定の名前: 名前の列 (230 px) に 1 行で入るように、「名前 (説明)」の説明はツールチップに回す
caption = string(caption); short = caption; tip = "";
if strlength(caption) > 16 && contains(caption, " (")
    paren = extractAfter(caption, " (");
    if strlength(paren) <= 7, return; end          % 単位だけの短い括弧 ((秒)・(px) など) は残す
    short = extractBefore(caption, " (");
    tip = caption;
end
end

function [need, detail, sat] = eitherText(T)
% 「どちらか必須」の行に、組になる相手 (同じ区分の「どちらか必須」) の名前を入れる。例: 「どちらか必須 (Photoshop か Poppler)」。
% 組のどちらかが使えるときは、使えない側の詳細を「… があるので不要」にする (どちらかの対象が分かるように)
need = string(T.need); detail = string(T.detail); sat = false(height(T), 1);   % sat: 使えないが、組のほかで足りている
short = regexprep(string(T.name), '\s*\(.*$', '');      % 「Adobe Photoshop」「Poppler」など (括弧の説明を除く)
short = regexprep(short, '^Adobe\s+', '');
for i = 1:height(T)
    if need(i) ~= tr("どちらか必須"), continue; end
    k = T.group == T.group(i) & string(T.need) == tr("どちらか必須");
    if nnz(k) <= 2
        need(i) = tr("どちらか必須 (") + join(short(k), tr(" か ")) + ")";
    else                                       % 3 つ以上 (音声の元など): 区分の中のどれか 1 つ
        need(i) = tr("いずれか 1 つ必須");                     % 区分は左の列に出るので、ここでは名前を挙げない
    end
    if ~T.ok(i) && any(T.ok(k))
        okNames = short(k & T.ok);
        if nnz(k) <= 2, by = join(okNames, tr("・"));
        else, by = okNames(1) + ternary(numel(okNames) > 1, tr(" など、ほかの") + T.group(i), "");
        end
        detail(i) = by + tr(" があるので不要 (") + detail(i) + ")";
        sat(i) = true;
    end
end
end

function p = privacyNotice(parent)
% 学習用の声・学習した声のモデルを外に出さないことと、外部のツールを使うときの注意 (Tag=notice。applyTheme が塗る)
p = uipanel(parent, BorderType="none", Tag="notice");
g = uigridlayout(p, [1 1], Padding=[10 6 10 6], Tag="notice");
uilabel(g, WordWrap="on", FontSize=11, Tag="notice", Text= ...
    tr("🔒 録った声・学習用の一覧・学習した声のモデルは、この PC の中のファイルにだけ保存します。アプリはこれらをネットワークに送りません。") + newline + ...
    tr("⚠ ただし、アプリの外のツールを使うときは、外に出ることがあります: 学習のツール (Style-Bert-VITS2・GPT-SoVITS) の Hugging Face などへの書き出し、") + ...
    tr("保存先や書き出した zip を置いたクラウドの同期フォルダ (MATLAB Drive・OneDrive など)、声のファイルを渡した生成 AI やクラウドのサービス。使う前に、そのツールの設定と送り先を確かめてください。"));
end

function styleNotice(fig, th)
% 注意の欄: 薄い暖色の塗りに、読みやすい字の色
set(findall(fig, Type="uipanel", Tag="notice"), BackgroundColor=th.ngFill);
set(findall(fig, Type="uigridlayout", Tag="notice"), BackgroundColor=th.ngFill);
set(findall(fig, Type="uilabel", Tag="notice"), FontColor=th.ngText);
end

function giveFocus(fig, b)
% 窓を前に出し、ボタンにキーボードの入力先を移す (Space が窓の KeyPressFcn に届くように)
if ~isvalid(fig), return; end
figure(fig);
try focus(b); catch, end
drawnow limitrate
end

function recLook(b, th, recording)
% 録音のボタンの見た目: 待っている間は赤い字、録音中は赤い塗りに白い字
if recording
    b.BackgroundColor = th.recFill; b.FontColor = [1 1 1];
else
    b.BackgroundColorMode = "auto"; b.FontColor = th.rec;
end
b.FontWeight = "bold";
end

function c = cardColor(fig)
% カードの下地: ライトは白、ダークは背景より少し明るく
c = fig.Color;
if mean(c) < 0.5, c = min(1, c + 0.06); else, c = [1 1 1]; end
end

function setPathLabel(lbl, p, prefix)
% パスはファイル名だけを見せ、全体はツールチップに
p = string(p);
if strlength(p) == 0
    lbl.Text = prefix + tr("(未設定)"); lbl.Tooltip = "";
else
    [~, nm, ext] = fileparts(p);
    lbl.Text = prefix + nm + ext; lbl.Tooltip = p;
end
end

function v = ternary(c, a, b)
if c, v = a; else, v = b; end
end

function c = ojtVoiceItems()
% 設定の［Open JTalk の声］の選択肢 {表示, 値} (SlideCore の一覧)
[ids, labels] = slc.ojtVoices();
c = {labels, ids};
end

function c = kokoroVoiceItems()
% 設定の［Kokoro の声］の選択肢 {表示, 値} (SlideCore の一覧)
[ids, labels] = slc.kokoroVoices();
c = {labels, ids};
end

function s = tr(s)
% 画面の文を画面の言語に訳す (vs.tr。日本語の文が鍵、表にない文は日本語のまま)
s = vs.tr(s);
end
