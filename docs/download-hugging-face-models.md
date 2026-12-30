# Download Hugging Face models on a Mac

A model on Hugging Face is a folder full of files. To run it locally, you rarely need all of them. This guide shows which ones to take, three ways to download them, and how to get them into Ollama, LM Studio, llama.cpp and MLX. You only need an account for models whose authors ask for one.

## Which files you need

Many models come in several formats, and your program needs only one. For example, [openai/whisper-large-v3](https://huggingface.co/openai/whisper-large-v3) has 21 files with 24.7 GB in total. Programs that use the Transformers library only need `model.safetensors` with 3.1 GB, and the small `.json` and `.txt` files. The other big files are the same model in other formats, or with a higher precision.

| Ending | What it is | Programs on a Mac |
|---|---|---|
| `.safetensors` | The model itself. Its settings are in the small files beside it, so take those too. | Python programs with Transformers. MLX and LM Studio use [versions made for MLX](https://huggingface.co/mlx-community). |
| `.gguf` | A single file with everything in it | Ollama, LM Studio, llama.cpp |
| `.bin` | Mostly an older format of PyTorch. It can run hidden code when it's opened, so take `.safetensors` if there is one. | Older Python programs, and whisper.cpp |

- **Sizes:** GGUF models often come in several, such as `Q8_0` and `Q4_K_M`. Take one. The smaller ones give up some quality. LM Studio [advises](https://lmstudio.ai/docs/app/basics/download-model) 4 bits (`Q4`) or more, if your Mac can handle it.
- **Parts:** files like `model-00001-of-00004.safetensors` belong together. You need all four.

## In Downloader for Mac

[Downloader for Mac](index.md) is a free app for Macs with Apple silicon and macOS 26 or later.

1. [Install the app](installation.md), and copy the address of the model's page from your browser.
2. Paste it into the app's window with ⌘V.
3. Tick the files you need, and click **Download**.

![The files of a model, with three of them ticked](images/choose-light.webp#gh-light-mode-only)
![The files of a model, with three of them ticked](images/choose-dark.webp#gh-dark-mode-only)

The picture is only an example. For Transformers, tick all small `.json` and `.txt` files.

The files go into a folder with the model's name. If the connection breaks, the app [continues where it stopped](usage.md#when-a-download-stops), even in the middle of a big file. Then it compares the big files with [the checksums](usage.md#checksums) that Hugging Face publishes. If you use another program, you can [check them yourself](check-sha256-on-mac.md). If your models belong on another disk, give Hugging Face [its own folder](settings.md#folders).

### Models that need a sign-in

Some models are *gated*: you have to sign in and accept the authors' terms first.

1. Choose **Hugging Face** in the app's sidebar, and sign in.
2. Open the model's page there, and accept the terms. The authors usually get your username and email address.
3. Paste the link as above. Some authors check each request by hand, so it can take a while.

## With the `hf` command

The Hugging Face CLI is a command for the Terminal, called `hf`. Install it with [Homebrew](https://brew.sh):

```bash
brew install hf
```

This lists the files with their sizes, and downloads nothing:

```bash
hf download openai/whisper-large-v3 --dry-run
```

This downloads only the right ones, into a folder of your choice:

```bash
hf download openai/whisper-large-v3 \
  --include "model.safetensors" --include "*.json" --include "*.txt" \
  --local-dir ~/Downloads/whisper-large-v3
```

- Each name or pattern needs its own `--include`.
- Without `--local-dir`, the files go to the hidden folder `~/.cache/huggingface/hub`. MLX and llama.cpp use it, too.
- After an interruption, type the command again. Complete files stay, but version 2.8 [starts an unfinished one over](https://github.com/huggingface/huggingface_hub/issues/4196). Hugging Face is working on that.

For a gated model, accept the terms on its page first. Then sign in, and download it as above:

```bash
hf auth login
```

Press Return to sign in with your browser. The command then shows a link, and a code to enter there.

## In the browser

Open the model's page, click **Files and versions**, and then the arrow beside a file. That's enough for a single `.gguf` file. With more files, you have to click each one, and put them into a folder.

For single files of more than 50 GB, use `hf`. Hugging Face [doesn't support them](https://github.com/huggingface/xet-core/issues/592) in browsers and other programs. That includes Downloader for Mac, which tells you so.

## Get them into Ollama, LM Studio, llama.cpp or MLX

| Program | With the files you have | Or let it download by itself |
|---|---|---|
| [Ollama](https://docs.ollama.com/import) | In the file's folder, type `echo "FROM ./file.gguf" > Modelfile`, and then `ollama create my-model`. Ollama makes a copy, so you can delete yours. | `ollama run hf.co/USER/MODEL` |
| [LM Studio](https://lmstudio.ai/docs/app/advanced/import-model) | `lms import ~/Downloads/file.gguf` moves it to the right folder | Paste the model's link into the search |
| [llama.cpp](https://github.com/ggml-org/llama.cpp) | `llama cli -m ~/Downloads/file.gguf` | `llama cli -hf USER/MODEL` |
| [MLX LM](https://github.com/ml-explore/mlx-lm) | `mlx_lm.chat --model ~/Downloads/FOLDER` | `mlx_lm.chat --model USER/MODEL` |

If you need a model in only one of them, it's easiest to let it download by itself.

## When the download is slow

- **Test it.** Hugging Face has [a speed test](https://fast.hf.co). If that's as slow as your download, no program can change it. If it's much faster, try another of the ways above.
- **Take less.** In the example above, that's 3.1 GB instead of 24.7.
- **Let it run at night.** The app has [a schedule](settings.md#schedule) for that, and your Mac can go to sleep afterwards.
- **Skip `hf_transfer`.** Many instructions recommend it, but Hugging Face [doesn't use it any more](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables).
- **More connections** only help if a site limits each one. We haven't measured whether Hugging Face does. More is in [Faster downloads on a Mac](faster-downloads-on-mac.md).
