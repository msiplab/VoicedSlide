function chat = llmChat(sys, cfg)
% LLMCHAT  設定 (cfg.llmProvider / cfg.llmModel) に従って LLM の会話オブジェクトを作る
%
%   chat = vs.llmChat("システムプロンプト", cfg);  text = generate(chat, prompt);
%
%   「Large Language Models (LLMs) with MATLAB」アドオンの openAIChat / ollamaChat を使う。
%     cfg.llmProvider = "openai" … 環境変数 OPENAI_API_KEY が必要
%     cfg.llmProvider = "ollama" … Ollama を起動し、cfg.llmModel のモデルを入れておく

if exist("openAIChat", "file") == 0
    error("vs:noLLM", [char(vs.tr("LLM を使うには「Large Language Models (LLMs) with MATLAB」")) ...
        char(vs.tr("アドオンが必要です (アドオン エクスプローラーで検索してインストール)。"))]);
end
switch cfg.llmProvider
    case "openai"
        if isfield(cfg, "localOnly") && cfg.localOnly
            error("slc:localOnly", vs.tr("「ローカルだけで処理する」がオンなので、OpenAI には送りません (Ollama を使ってください)。"));
        end
        if strlength(cfg.llmModel) > 0
            chat = openAIChat(sys, ModelName=cfg.llmModel);
        else
            chat = openAIChat(sys);
        end
    case "ollama"
        if strlength(cfg.llmModel) == 0, error(vs.tr("Ollama のモデル名 (llmModel) を設定してください。")); end
        chat = ollamaChat(cfg.llmModel, sys);
    otherwise
        error(vs.tr("未知の LLM です: %s"), cfg.llmProvider);
end
end
