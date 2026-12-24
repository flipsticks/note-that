#include "llama.h"
#include "ggml.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <string>
#include <unistd.h>
#include <vector>

namespace {

void silent_log_callback(enum ggml_log_level level, const char *text, void *user_data) {
    (void)level;
    (void)text;
    (void)user_data;
}

static const char kB64Table[] =
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

std::string base64_encode(const std::string &in) {
    std::string out;
    out.reserve(((in.size() + 2) / 3) * 4);
    int val = 0, valb = -6;
    for (unsigned char c : in) {
        val = (val << 8) + c;
        valb += 8;
        while (valb >= 0) {
            out.push_back(kB64Table[(val >> valb) & 0x3F]);
            valb -= 6;
        }
    }
    if (valb > -6) {
        out.push_back(kB64Table[((val << 8) >> (valb + 8)) & 0x3F]);
    }
    while (out.size() % 4) {
        out.push_back('=');
    }
    return out;
}

std::string base64_decode(const std::string &in) {
    std::vector<int> T(256, -1);
    for (int i = 0; i < 64; i++) {
        T[static_cast<unsigned char>(kB64Table[i])] = i;
    }
    std::string out;
    out.reserve((in.size() * 3) / 4);
    int val = 0, valb = -8;
    for (unsigned char c : in) {
        if (T[c] == -1) {
            if (c == '=') break;
            continue;
        }
        val = (val << 6) + T[c];
        valb += 6;
        if (valb >= 0) {
            out.push_back(char((val >> valb) & 0xFF));
            valb -= 8;
        }
    }
    return out;
}

std::vector<llama_token> tokenize_string(
    const llama_vocab *vocab,
    const std::string &text,
    bool add_special,
    bool parse_special
) {
    int32_t n = llama_tokenize(
        vocab,
        text.c_str(),
        static_cast<int32_t>(text.size()),
        nullptr,
        0,
        add_special,
        parse_special
    );
    if (n < 0) n = -n;
    std::vector<llama_token> tokens(static_cast<size_t>(n));
    int32_t actual = llama_tokenize(
        vocab,
        text.c_str(),
        static_cast<int32_t>(text.size()),
        tokens.data(),
        static_cast<int32_t>(tokens.size()),
        add_special,
        parse_special
    );
    if (actual < 0) {
        tokens.clear();
    } else {
        tokens.resize(static_cast<size_t>(actual));
    }
    return tokens;
}

std::string token_to_piece(const llama_vocab *vocab, llama_token token) {
    char buf[128];
    int32_t n = llama_token_to_piece(vocab, token, buf, sizeof(buf), 0, false);
    if (n < 0) {
        std::string large(static_cast<size_t>(-n), '\0');
        n = llama_token_to_piece(vocab, token, large.data(), static_cast<int32_t>(large.size()), 0, false);
        if (n > 0) {
            large.resize(static_cast<size_t>(n));
            return large;
        }
        return "";
    }
    return std::string(buf, static_cast<size_t>(n));
}

bool decode_tokens(
    llama_context *ctx,
    const std::vector<llama_token> &tokens,
    int32_t start_pos,
    int32_t batch_size
) {
    if (tokens.empty()) return true;
    for (size_t offset = 0; offset < tokens.size(); offset += static_cast<size_t>(batch_size)) {
        size_t chunk = std::min(static_cast<size_t>(batch_size), tokens.size() - offset);
        llama_batch batch = llama_batch_init(static_cast<int32_t>(chunk), 0, 1);
        for (size_t i = 0; i < chunk; i++) {
            batch.token[i] = tokens[offset + i];
            batch.pos[i] = start_pos + static_cast<int32_t>(offset + i);
            batch.n_seq_id[i] = 1;
            batch.seq_id[i][0] = 0;
            batch.logits[i] = (offset + i + 1 == tokens.size()) ? 1 : 0;
        }
        batch.n_tokens = static_cast<int32_t>(chunk);
        int rc = llama_decode(ctx, batch);
        llama_batch_free(batch);
        if (rc != 0) return false;
    }
    return true;
}

std::string strip_think_blocks(const std::string &raw) {
    std::string s = raw;
    while (true) {
        size_t start = s.find("<think>");
        if (start == std::string::npos) break;
        size_t end = s.find("</think>", start);
        if (end == std::string::npos) {
            s.erase(start);
            break;
        }
        s.erase(start, (end + 8) - start);
    }
    return s;
}

std::string trim_end_sentinel(std::string s) {
    // Remove trailing whitespace/newlines before checking END sentinel
    auto trim_right = [](std::string &str) {
        while (!str.empty() && (str.back() == ' ' || str.back() == '\t' || str.back() == '\r' || str.back() == '\n')) {
            str.pop_back();
        }
    };
    size_t nl_end = s.find("\nEND\n");
    if (nl_end != std::string::npos) {
        s.erase(nl_end);
        trim_right(s);
        return s;
    }
    trim_right(s);
    if (s.size() >= 4 && s.compare(s.size() - 4, 4, "\nEND") == 0) {
        s.erase(s.size() - 4);
        trim_right(s);
    } else if (s == "END") {
        s.clear();
    }
    return s;
}

std::string generate_response(
    llama_context *ctx,
    const llama_vocab *vocab,
    llama_sampler *sampler,
    int32_t cur_pos,
    int32_t n_ctx,
    int32_t max_tokens,
    int32_t &out_gen_tokens
) {
    std::string generated;
    generated.reserve(512);
    out_gen_tokens = 0;

    llama_batch single = llama_batch_init(1, 0, 1);
    for (int32_t step = 0; step < max_tokens && cur_pos < n_ctx - 2; step++) {
        llama_token next_tok = llama_sampler_sample(sampler, ctx, -1);
        llama_sampler_accept(sampler, next_tok);

        if (llama_vocab_is_eog(vocab, next_tok)) {
            break;
        }
        out_gen_tokens++;
        generated += token_to_piece(vocab, next_tok);

        // Stop cleanly if the model emits a standalone END sentinel line
        if (generated.find("\nEND\n") != std::string::npos ||
            (generated.size() >= 4 && generated.compare(generated.size() - 4, 4, "\nEND") == 0)) {
            break;
        }

        single.token[0] = next_tok;
        single.pos[0] = cur_pos++;
        single.n_seq_id[0] = 1;
        single.seq_id[0][0] = 0;
        single.logits[0] = 1;
        single.n_tokens = 1;

        if (llama_decode(ctx, single) != 0) {
            break;
        }
    }
    llama_batch_free(single);

    return trim_end_sentinel(strip_think_blocks(generated));
}

bool build_template_split(
    const llama_model *model,
    const std::string &system_prompt,
    std::string &out_prefix,
    std::string &out_suffix
) {
    const std::string sentinel = "__NT_USER_PAYLOAD_SENTINEL__";
    const char *tmpl = llama_model_chat_template(model, nullptr);
    if (tmpl != nullptr && tmpl[0] != '\0') {
        llama_chat_message msgs[2] = {
            {"system", system_prompt.c_str()},
            {"user", sentinel.c_str()}
        };
        int32_t needed = llama_chat_apply_template(tmpl, msgs, 2, true, nullptr, 0);
        if (needed > 0) {
            std::string rendered(static_cast<size_t>(needed) + 1, '\0');
            int32_t written = llama_chat_apply_template(
                tmpl, msgs, 2, true, rendered.data(), static_cast<int32_t>(rendered.size())
            );
            if (written > 0) {
                rendered.resize(static_cast<size_t>(written));
                size_t pos = rendered.find(sentinel);
                if (pos != std::string::npos) {
                    out_prefix = rendered.substr(0, pos);
                    out_suffix = rendered.substr(pos + sentinel.size());
                    return true;
                }
            }
        }
    }
    // Clean ChatML fallback (Qwen2.5 / Qwen3 standard format)
    out_prefix = "<|im_start|>system\n" + system_prompt + "<|im_end|>\n<|im_start|>user\n";
    out_suffix = "<|im_end|>\n<|im_start|>assistant\n";
    return true;
}

} // namespace

int main(int argc, char **argv) {
    std::string model_path;
    std::string system_prompt =
        "You are a sharp classroom board scribe. Distill the single most recent substantive "
        "point into structured plain lines ending with END.";
    int32_t n_ctx = 8192;
    int32_t max_tokens = 224;
    int32_t n_threads = 4;

    for (int i = 1; i < argc; i++) {
        std::string arg = argv[i];
        if (arg == "--model" && i + 1 < argc) {
            model_path = argv[++i];
        } else if (arg == "--ctx" && i + 1 < argc) {
            n_ctx = std::max(512, std::min(32768, std::atoi(argv[++i])));
        } else if (arg == "--max-tokens" && i + 1 < argc) {
            max_tokens = std::max(32, std::min(512, std::atoi(argv[++i])));
        } else if (arg == "--threads" && i + 1 < argc) {
            n_threads = std::max(1, std::min(8, std::atoi(argv[++i])));
        } else if (arg == "--system-b64" && i + 1 < argc) {
            std::string decoded = base64_decode(argv[++i]);
            if (!decoded.empty()) system_prompt = decoded;
        }
    }

    if (model_path.empty()) {
        std::cout << "ERR missing --model\n" << std::flush;
        return 1;
    }

    llama_log_set(silent_log_callback, nullptr);
    ggml_log_set(silent_log_callback, nullptr);
    llama_backend_init();

    llama_model_params mparams = llama_model_default_params();
    mparams.n_gpu_layers = 999;
    mparams.load_mode = LLAMA_LOAD_MODE_MMAP;

    llama_model *model = llama_model_load_from_file(model_path.c_str(), mparams);
    if (!model) {
        std::cout << "ERR failed to load model\n" << std::flush;
        llama_backend_free();
        return 2;
    }

    const llama_vocab *vocab = llama_model_get_vocab(model);

    llama_context_params cparams = llama_context_default_params();
    cparams.n_ctx = static_cast<uint32_t>(n_ctx);
    cparams.n_batch = 512;
    cparams.n_ubatch = 512;
    cparams.n_threads = n_threads;
    cparams.n_threads_batch = std::min(8, n_threads + 2);
    cparams.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO;

    llama_context *ctx = llama_init_from_model(model, cparams);
    if (!ctx) {
        llama_model_free(model);
        llama_backend_free();
        std::cout << "ERR failed to create context\n" << std::flush;
        return 3;
    }

    // Pre-evaluate system prompt prefix ONCE into KV cache for near-instant inference.
    std::string prompt_prefix, prompt_suffix;
    build_template_split(model, system_prompt, prompt_prefix, prompt_suffix);
    std::vector<llama_token> prefix_tokens = tokenize_string(vocab, prompt_prefix, true, true);
    int32_t prefix_len = static_cast<int32_t>(prefix_tokens.size());

    if (!decode_tokens(ctx, prefix_tokens, 0, static_cast<int32_t>(cparams.n_batch))) {
        llama_free(ctx);
        llama_model_free(model);
        llama_backend_free();
        std::cout << "ERR failed to warm system prompt\n" << std::flush;
        return 4;
    }
    bool prefix_cache_valid = true;

    // Build reusable greedy + mild repeat-penalty sampler chain for crisp, deterministic notes
    llama_sampler_chain_params sparams = llama_sampler_chain_default_params();
    llama_sampler *sampler = llama_sampler_chain_init(sparams);
    llama_sampler_chain_add(sampler, llama_sampler_init_penalties(llama_vocab_n_tokens(vocab), 64, 1.05f, 0.0f, 0.0f));
    llama_sampler_chain_add(sampler, llama_sampler_init_greedy());

    std::cout << "READY " << prefix_len << " " << n_ctx << "\n" << std::flush;

    std::string line;
    while (std::getline(std::cin, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line == "QUIT") break;
        if (line == "PING") {
            std::cout << "PONG\n" << std::flush;
            continue;
        }

        if (line.rfind("CUSTOM ", 0) == 0) {
            std::string args = line.substr(7);
            size_t sp = args.find(' ');
            if (sp == std::string::npos) {
                std::cout << "ERR invalid CUSTOM arguments\n" << std::flush;
                continue;
            }
            std::string custom_sys = base64_decode(args.substr(0, sp));
            std::string custom_usr = base64_decode(args.substr(sp + 1));

            std::string custom_prefix, custom_suffix;
            build_template_split(model, custom_sys, custom_prefix, custom_suffix);
            std::vector<llama_token> c_prefix_tokens = tokenize_string(vocab, custom_prefix, true, true);
            std::vector<llama_token> c_user_tokens = tokenize_string(vocab, custom_usr + custom_suffix, false, true);

            int32_t c_prefix_len = static_cast<int32_t>(c_prefix_tokens.size());
            int32_t max_c_user_tokens = n_ctx - c_prefix_len - max_tokens - 16;
            if (max_c_user_tokens < 64) max_c_user_tokens = 64;
            if (static_cast<int32_t>(c_user_tokens.size()) > max_c_user_tokens) {
                c_user_tokens.erase(
                    c_user_tokens.begin(),
                    c_user_tokens.begin() + (static_cast<int32_t>(c_user_tokens.size()) - max_c_user_tokens)
                );
            }

            llama_memory_seq_rm(llama_get_memory(ctx), 0, 0, -1);
            llama_sampler_reset(sampler);
            prefix_cache_valid = false;

            if (!decode_tokens(ctx, c_prefix_tokens, 0, static_cast<int32_t>(cparams.n_batch)) ||
                !decode_tokens(ctx, c_user_tokens, c_prefix_len, static_cast<int32_t>(cparams.n_batch))) {
                std::cout << "ERR decode failed\n" << std::flush;
                continue;
            }

            int32_t c_user_len = static_cast<int32_t>(c_user_tokens.size());
            int32_t cur_pos = c_prefix_len + c_user_len;
            int32_t gen_tokens = 0;
            std::string cleaned = generate_response(ctx, vocab, sampler, cur_pos, n_ctx, max_tokens, gen_tokens);
            std::cout << "OKM " << c_prefix_len << " " << c_user_len << " " << gen_tokens << " " << n_ctx << " "
                      << base64_encode(cleaned) << "\n" << std::flush;

            // Immediately re-warm the default DISTILL system prompt into KV cache for fast next capture.
            llama_memory_seq_rm(llama_get_memory(ctx), 0, 0, -1);
            prefix_cache_valid = decode_tokens(ctx, prefix_tokens, 0, static_cast<int32_t>(cparams.n_batch));
            continue;
        }

        if (line.rfind("DISTILL ", 0) != 0) {
            std::cout << "ERR unknown command\n" << std::flush;
            continue;
        }

        if (!prefix_cache_valid) {
            llama_memory_seq_rm(llama_get_memory(ctx), 0, 0, -1);
            if (!decode_tokens(ctx, prefix_tokens, 0, static_cast<int32_t>(cparams.n_batch))) {
                std::cout << "ERR failed to rewarm system prompt\n" << std::flush;
                continue;
            }
            prefix_cache_valid = true;
        }

        std::string user_prompt = base64_decode(line.substr(8));
        std::string full_turn = user_prompt + prompt_suffix;
        std::vector<llama_token> user_tokens = tokenize_string(vocab, full_turn, false, true);

        int32_t max_user_tokens = n_ctx - prefix_len - max_tokens - 16;
        if (max_user_tokens < 64) max_user_tokens = 64;
        if (static_cast<int32_t>(user_tokens.size()) > max_user_tokens) {
            // Keep the tail (most recent speech!) if excerpt exceeds context budget
            user_tokens.erase(
                user_tokens.begin(),
                user_tokens.begin() + (static_cast<int32_t>(user_tokens.size()) - max_user_tokens)
            );
        }

        // Preserve cached system prompt in [0, prefix_len) and clear only the previous turn
        llama_memory_seq_rm(llama_get_memory(ctx), 0, prefix_len, -1);
        llama_sampler_reset(sampler);

        if (!decode_tokens(ctx, user_tokens, prefix_len, static_cast<int32_t>(cparams.n_batch))) {
            std::cout << "ERR decode failed\n" << std::flush;
            continue;
        }

        int32_t user_len = static_cast<int32_t>(user_tokens.size());
        int32_t cur_pos = prefix_len + user_len;
        int32_t gen_tokens = 0;
        std::string cleaned = generate_response(ctx, vocab, sampler, cur_pos, n_ctx, max_tokens, gen_tokens);
        std::cout << "OKM " << prefix_len << " " << user_len << " " << gen_tokens << " " << n_ctx << " "
                  << base64_encode(cleaned) << "\n" << std::flush;
    }

    // Clean teardown before immediate _exit(0) so ggml Metal global destructors never abort
    llama_sampler_free(sampler);
    llama_free(ctx);
    llama_model_free(model);
    llama_backend_free();
    _exit(0);
}
