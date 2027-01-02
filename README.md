# SathiAi

**Sathi** is a Generative AI client plugin designed particularly for **Dank Material Shell**. It enables you to interact with Large Language Models (LLMs) directly from your desktop shell making it easy to ask questions and find commands without needing to switch apps or open a browser.

https://github.com/user-attachments/assets/0e90c1ff-e7d1-4b15-98a0-434727c99665

## Features

- 💬 **Desktop Chat Interface**: Talk to AI without opening a browser.
- ⚡ **Multi-Instance Support**: Add multiple provider instances (e.g., work vs. personal keys, remote vs. local models).
- 🔌 **Unified Endpoints**: Connect to **Google Gemini**, **Anthropic Claude**, and any **OpenAI Compatible** endpoint (supports OpenAI, Ollama, LM Studio, vLLM, etc.).
- 🌐 **Google Search Grounding**: Enable real-time internet grounding for Gemini models, complete with clickable source chips!
- 🎨 **Rich Formatting**: Chat bubbles support markdown formatting, syntax-highlighted code blocks, and easy "copy to clipboard" functionality.
- 📊 **Token & Cost Tracking**: Hover over the info icon on messages to view token usage and estimated costs.
- 💾 **Persistent History**: Optionally persist your chat sessions across reboots.
- 🧠 **Smarter Context**: Optional context-bucket routing that sends the AI only the relevant slices of older conversations instead of the full history, cutting token spend on long chats.
- 🎭 **Context Control**: Customize the System Prompt to define the AI's persona.
- 📌 **Pin to Top**: Keep the chat visible while you work. You can still use other apps underneath it.

## Personal instructions and skills

**Use personal instructions and skills from `~/.agents`** is off by default. This option requires Python 3 and works with OpenAI-compatible, Gemini and Anthropic chat models. Sathi blocks personal files for CLI agents, Hermes and OpenClaw because they control their own tools and retain their own sessions.

When enabled, Sathi reads `~/.agents/AGENTS.md` each time you send a message. If it is absent, Sathi tries `~/.agents/agent.md`. The active model receives these preferences in the user message. Missing or unreadable preferences do not prevent chat or skill discovery.

Type `/skills` at the start of the composer and add a space and search terms to filter by name or description. Click a skill or use ↑ and ↓ followed by Enter. Escape dismisses the list. Select the chip to remove it, or add task details and press **Send** or Enter to use it once. Turning the setting off clears the selection and stops including personal files in future requests.

Install each skill in its own directory. For example, save this as `~/.agents/skills/proofread/SKILL.md`.

```markdown
---
name: proofread
description: Check the draft for grammar and clarity
---
Return a corrected draft followed by a short explanation of the edits.
```

Use UTF-8 files up to 256 KiB. The reader skips symlinks, including linked directories, and skills without a name, description and body. It accepts plain or quoted names and descriptions and indented block descriptions.

Browsing stays local. On Send, Sathi reads only the preferences and the selected skill file. The skill name appears in chat. Sathi keeps file contents out of saved messages and background summaries, though a model may quote them in its answer. The provider's retention policy applies to submitted content.

Skills grant no permissions. A skill can request the folder commands below only when you enable them and select a folder. Each operation still requires approval and runs in the sandbox. Sathi never runs scripts from a skill directory.

## Optional folder commands

**Allow Sathi command tools** is off by default, including after an upgrade. Only the **OpenAI Compatible** adapter supports Sathi-managed commands. Choose a model and endpoint that implement Chat Completions function calls and tool messages. Gemini and Anthropic still use ordinary chat. Codex CLI, Antigravity and other ACP agents, Hermes and OpenClaw manage their own tools and permissions. This switch neither grants nor revokes their permissions.

### Set up on x86-64 Linux

Install a static BusyBox at `/usr/bin/busybox` (for example, Debian's `busybox-static`), make, a C compiler, static libc and recent Linux headers. From the installed plugin directory run `make -C commands` as your regular user, then run `commands/runner probe`. Rebuild after runner updates. Never install the helper setuid. The probe should report `completed`. Missing binaries, disabled unprivileged user namespaces, blocked mounts or unavailable seccomp prevent execution. Sathi shows the failure in chat. Ordinary chat remains available.

1. Enable **Allow Sathi command tools** in Settings. Select an OpenAI-compatible model, choose **Choose folder** in chat and ask “What’s taking up space in this folder?” The selection applies to the next message only.
2. Review the operation, read-only folder, model and provider endpoint. **Run once** approves one step. **Deny** or **Stop** ends the sequence. Each further step needs approval, with three steps at most. Turning the setting off also cancels the sequence.
3. Expand **Commands (n)** under the answer or error to inspect the local results. The listing includes hidden names. The size report counts allocated KiB recursively and shows top-level entries and a total. Neither operation follows symlinks. Truncated or failed reports can be incomplete.

Folder turns use ordinary linear chat history and skip smart routing. The provider receives bounded stdout and stderr as untrusted tool data, including filenames that may be sensitive. The local folder path is not a tool argument sent to the model. Command details stay in the current UI session. The user message and final answer follow normal history settings, so details the model quotes can persist.

The helper accepts only fixed BusyBox arguments. It verifies the directory identity and rejects symlink paths, the filesystem root and unsupported filesystems. Supported filesystems are ext4, XFS, Btrfs, tmpfs and overlayfs. A private mount namespace contains a read-only root with BusyBox, a non-recursive read-only folder bind and a 1 MiB scratch tmpfs. The command has no host device access, inherited environment, network or socket access. Seccomp forbids spawning processes. Limits are 64 MiB address space, 5 CPU seconds, 8 elapsed seconds and 8 KiB per output stream. There is no unsandboxed fallback.

### Verify the boundary

On a disposable Linux system with the prerequisites above, run the following as a regular user from the plugin directory. The test-only binary uses the same sandbox to attempt reads and writes unavailable through chat. Keep it outside the plugin.

```sh
make -C commands
testdir=$(mktemp -d)
cc -static -O2 tests/boundary.c -o "$testdir/boundary"
sh tests/boundary.sh commands/runner "$testdir/boundary"
rm -r "$testdir"
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input tests
```

## Limitations

- When listing models, we get all available models offered by a service. Users will need to know which model they want to use, especially on local servers.
- Complex nested markdown (e.g., tables) may have rendering quirks in QML `TextEdit`.

## Installation

### Prerequisites

- Dank Material Shell
- A supported provider API key, an OpenAI-compatible server, or a supported CLI installed and signed in on your computer.

### 1. Install Plugin Dependencies

- Install the plugin to your plugins directory (`~/.config/DankMaterialShell/plugins`) by default.
- Enable the plugin in the Dank Material Shell plugins screen.
- Add the widget to your widgets tab.
- (Optional) - Add a shortcut key to open the plugin. In `niri/config.kdl` you can add something like: `Mod+Shift+Space { spawn-sh "dms ipc call widget toggle sathiAi"; }`

### 2. Configuration

1. Enable the plugin in Dank Settings.
2. Open the **Sathi** settings page. Under **Chat window**, choose **Popout** (default) or **Slideout**. Slideout opens from the right edge of the screen where you click the bar icon. Drag the slideout’s left edge to resize it. Sathi remembers the width you choose. Choose **Open as window** to move the conversation into a desktop window. **Return to slideout** docks it again.
3. Under the **AI Providers** section, select a Provider Type:
   - **Google Gemini**: Requires an API Key from [Google AI Studio](https://aistudio.google.com/). Allows enabling Google Search Grounding.
   - **Anthropic Claude**: Requires an API Key from the [Claude Platform](https://platform.claude.com/settings/keys).
   - **OpenAI Compatible**: Can be used for OpenAI itself, or local servers like Ollama/LM Studio.
     - For OpenAI: Leave the URL as `https://api.openai.com` and enter your API Key.
     - For Ollama: Set the URL to `http://localhost:11434` and leave the API key blank.
     - For LM Studio: Set the URL to `http://localhost:1234` and leave the API key blank.
   - **Antigravity CLI**, **Codex CLI**, or **Local CLI (ACP)** use an installed command-line agent. See the local CLI setup below.
4. Click **Add Provider**. You can add as many as you need!
5. (Optional) Set a custom **System Prompt** to define the AI's persona, and configure your History limits.
6. (Optional) Enable **Smarter Context** and pick a **Fast Model** (a small, cheap model is ideal).

## Local CLI providers

Sign in through the CLI in a terminal, then add **Antigravity CLI** or **Codex CLI** in Sathi settings. Sathi launches `agy acp --sandbox` or `codex app-server` and lists the models the agent offers. The CLI uses its own account, credentials, and usage limits. If DMS cannot find the command, replace the executable name with its absolute path.

For another agent that speaks the [Agent Client Protocol](https://agentclientprotocol.com/), choose **Local CLI (ACP)** and enter its executable and arguments as a JSON array, for example `["/opt/my-agent/bin/agent", "acp"]`. Sathi launches that array directly when the provider is enabled. An ACP agent that offers no model selector appears as **Agent default**.

When a model offers reasoning controls, the current **Thinking level** appears beside the model name. Click either label to see its options. Sathi uses the CLI’s setting until you pick a level and remembers your choice per provider instance and model. A change applies to the next message in the same conversation.

Each tab has a separate agent conversation per provider instance and model. Follow-ups send only the new message. **Persist Chat History** lets Sathi save the session ID for the next launch. Codex can resume its threads, and ACP agents can resume when they support session loading. **Clear chat** starts fresh in Sathi. The CLI controls retention of its own transcripts.

Local agents manage their context and are excluded from Smarter Context routing and background summarization. Codex runs with a read-only sandbox. Sathi cancels ACP permission prompts and does not provide client-side filesystem or terminal tools. The installed agent's own settings govern tools it can use independently.

## Smarter Context

Instead of re-sending the entire chat history with every message, Smarter Context groups older
turns into summarized *context buckets*. For each message the AI is shown a compact manifest of
those buckets and decides one of three things:

- **Answer directly** — no older context needed, nothing extra is sent.
- **Request buckets** — it asks for specific buckets (e.g. `[[NEED_CONTEXT: b3, b7]]`) and
  receives only their summaries plus their most recent messages in a hidden follow-up turn.
- **Start a new topic** — the exchange is filed into a fresh bucket.

Buckets are re-summarized in the background using the **Fast Model** so the manifest stays
accurate. Negotiation turns are never stored in the chat, and their token usage is merged into
the final message's cost details — the info tooltip also names the context bucket the answer
was filed under. While the negotiation runs, the thinking bubble shows what is
happening (e.g. "Checking which context matters...", "Fetching relevant earlier context...").
If routing fails for any reason, the plugin silently falls back to the classic
full-recent-history behavior, so nothing ever blocks your chat.

## Usage

1. Click the **Sathi** widget in your shelf/panel or trigger your custom shortcut.
2. The bottom bar contains the **Usage** pie, Settings, Clear chat, and a pin toggle.
3. Click the model label and select your preferred model.
4. Type your message and press Enter!

### Chat tabs

Click **+** or press **Ctrl+T** to open a fresh chat with the current model. Pick a different model in the new tab if you want another agent. Changing models inside an existing tab keeps that conversation. Each tab has its own messages, draft, selected skill, folder selection, context summaries and agent sessions.

Click an emoji to switch chats, or use **Ctrl+Tab** and **Ctrl+Shift+Tab**. Hover over an emoji to see the model and a short preview. A hollow dot means a reply is in progress. A solid dot marks an unread reply. Under **Settings → Chat tabs**, choose **Top** (default) or **Side** for a vertical strip on the left.

**Clear chat** resets only the current conversation. Use **×** to close the current tab or middle-click an emoji to close that tab. Closing removes its saved history from Sathi. With **Persist Chat History** on, Sathi restores open tabs, model choices and the active tab after a restart. Drafts and folder permissions stay in memory only. Providers control any memory they maintain outside Sathi.

### Remaining usage

Hover over the pie to the left of Settings for the selected model’s lowest remaining percentage and that limit’s reset time. Click it to see all active models and agents grouped by provider. Each quota window has its own pie. A colored empty circle means **0%**. A gray circle means **N/A**. The panel still opens when the selected model has no data.

| Provider or tool | What Sathi can show |
| --- | --- |
| [OpenAI API](https://developers.openai.com/api/docs/guides/rate-limits) | Request, token and project-token rate limits from matching limit and remaining response headers. These short windows can expire within seconds. |
| [Anthropic](https://platform.claude.com/docs/en/api/rate-limits) | Request, combined token, input, output and priority limits where reported. Anthropic may round token counts. |
| [Codex CLI](https://developers.openai.com/codex/app-server/) | Primary and secondary windows from the signed-in account’s app server. The default quota is shared across models. Other named limits appear separately, since their IDs may not identify a model. Some account types lack these readings. |
| [Antigravity CLI](https://antigravity.google/docs/cli/commands/usage/) | With the standard `agy acp` command, optionally with `--sandbox`, version 1.5.22 or newer can report percentages through `agy usage`. Sathi matches exact model names and the documented Gemini Flash/Pro and Claude/GPT groups. Unmatched groups appear separately. Count-only output, other formats, custom arguments and API-key sign-in may leave models at N/A. |
| OpenAI-compatible endpoints, Ollama, LM Studio, Hermes and OpenClaw | Sathi reads recognized rate-limit headers when supplied by the server or gateway. Local deployments commonly omit them. |
| [Gemini API](https://ai.google.dev/gemini-api/docs/rate-limits), Google Search grounding and [other ACP agents](https://agentclientprotocol.com/protocol/v1/schema#usageupdate) | The normal integrations provide no separate remaining quota for these tools. Gemini users can check AI Studio. ACP context size and cost do not measure account allowance. |

HTTP readings come from ordinary chat and background replies, including rate-limit errors. Sathi never sends a test prompt or calculates remaining quota from message token counts. A 429 or a retry delay alone cannot establish 0%. Models that share a server limit may show different snapshots until each has received a response.

CLI checks run while chat is visible, every two minutes and on opening Usage, with at least one minute between reads per running client. Codex also sends live updates. Readings stay in memory and expire at the reported reset or after five minutes, whichever comes first. A failed refresh can leave a recent reading visible until it expires. Sathi never assumes a reset restores 100%.

#### Verifying remaining usage

Run `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input tests` with Qt 6. The usage suite covers simulated headers and CLI replies, expiry, errors, switching providers and grouping 200 models. For a UI check, resize the widget to 350 pixels, enable a model with thinking levels, and open Usage. Check that both selectors stay clickable, scroll to the last provider, and press Escape to dismiss the panel. Switch between a model with a reported quota and one without to check the tooltip and pie.

## Troubleshooting

- **"No models available" / "Empty response"**:
  - Ensure your API Keys are correct and have remaining quota.
  - If using Ollama/local servers, ensure the service is running and accessible at the provided URL.
  - Check the `dms` logs (`DMS_LOG_LEVEL=debug dms run`) for more details. The plugin logs extensive diagnostic information prefixed with `[Providers]`.

## Motivation

- Dank Matter Shell is dope as hell. Actually made me like my desktop.
- Niri is amazing it made me want to use my laptop.
- I find Ai convenient but all the ai clients i tried just didn't fit with my new found niri flow.
- DMS plugin system was easy to work with and i wanted to learn and try something.

## Ai Disclosure

Don't be surprised to learn that the AI agent was heavily vibe coded. (I hate the term vibe coded, so lets just say AI assisted.)

While I take pride in having written a big chunk of the initial code that  got the project started by hand and resolving logic that the AI just couldn't get right, I also used AI to do a bunch of tedious, monotonous tasks, which in my opinion is the perfect use of it.

Initially I wanted to learn QML which was the motivation behind getting this started. But as it became more useful to me the more I leaned on AI to fill in gaps. As the app grew so did my reliance on AI to keep it going. 

Call it slop - but I still think I did a pretty good job dictating its direction.

## Screenshots

- <img width="1386" height="938" alt="sathi-ai" src="https://github.com/user-attachments/assets/9721effc-c5e0-4269-8170-a4e0b8a95d02" />

## Attributions

<a href="https://www.flaticon.com/free-icons/sparkle" title="sparkle icons">Sparkle icons created by Muhammad_Usman - Flaticon</a>

## License

[MIT](LICENSE)
