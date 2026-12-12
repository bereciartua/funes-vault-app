# Phase 6c.1: provider embeddings as a second index

Date: 2026-12-12 14:27. Fixtures: memories-200 (EN) and memories-200-es (ES translation), queries-30 (raw EN), queries-30-expanded (EN task + keywords), queries-30-es (raw ES), queries-30-es-expanded (ES task + ES keywords). Cloud limit `internal`: 141 of 200 memories get a provider vector; 59 keep only bge, holding 26 of 71 relevant labels.

Methods: **hybrid** = the model's vectors on every memory (as for a local model, or a cloud limit of Secret); **dual@limit** = ADR-0023: provider score where the memory has a provider vector (within the limit), bge-small's otherwise, each min-max normalized over its own pool (bge over the whole vault); **dual-b@limit** = the same with bge normalized over the bge-only memories; **ens** = mean of the two normalized scores where both exist. **dualz** / **dualq** = the same with each index z-scored / percentile-ranked over its own pool. "R@5 bge-only" = micro recall@5 of the relevant labels on memories above the limit.

Thresholds: percentiles of non-relevant cosines on raw EN tasks: vault p78.1 (where bge's 0.50 sits), retrieval p90.

| Model | Model id | Dims | Vault / retrieval threshold (raw cosine) | Query ms p50 | Runtime |
|---|---|---|---|---|---|
| bge-small | BAAI/bge-small-en-v1.5 | 384 | 0.50 / 0.55 | 4.8 | sentence-transformers, PyTorch 2.14.1 mps fp32 |
| ollama-qwen3-0.6b | qwen3-embedding:0.6b | 1024 | 0.24 / 0.29 | 14.2 | http://127.0.0.1:11434/v1 (openai) |
| lmstudio-qwen3-0.6b | text-embedding-qwen3-embedding-0.6b | 1024 | 0.24 / 0.29 | 17.5 | http://127.0.0.1:1235/v1 (openai) |
| lmstudio-nomic-v1.5 | text-embedding-nomic-embed-text-v1.5 | 768 | 0.56 / 0.59 | 5.9 | http://127.0.0.1:1235/v1 (openai) |
| lmstudio-nomic-v1.5-noprefix | text-embedding-nomic-embed-text-v1.5 | 768 | 0.49 / 0.53 | 5.6 | http://127.0.0.1:1235/v1 (openai) |

## EN vault, raw EN tasks

| Method | R@5 | R@30 | MRR | R@5 bge-only labels |
|---|---|---|---|---|
| fts5-porter | 0.567 | 0.706 | 0.714 | 0.462 |
| bge-small hybrid (today) | 0.689 | 0.894 | 0.825 | 0.731 |
| ollama-qwen3-0.6b alone | 0.733 | 0.956 | 0.820 | 0.692 |
| ollama-qwen3-0.6b hybrid | 0.711 | 0.961 | 0.839 | 0.731 |
| ollama-qwen3-0.6b dual@limit | 0.678 | 0.939 | 0.853 | 0.692 |
| ollama-qwen3-0.6b dual-b@limit | 0.644 | 0.939 | 0.853 | 0.731 |
| ollama-qwen3-0.6b dualz@limit | 0.722 | 0.956 | 0.825 | 0.731 |
| ollama-qwen3-0.6b dualq@limit | 0.594 | 0.944 | 0.786 | 0.538 |
| ollama-qwen3-0.6b ens@all | 0.722 | 0.961 | 0.842 | 0.731 |
| ollama-qwen3-0.6b ens@limit | 0.678 | 0.939 | 0.858 | 0.692 |
| lmstudio-qwen3-0.6b alone | 0.722 | 0.956 | 0.836 | 0.692 |
| lmstudio-qwen3-0.6b hybrid | 0.711 | 0.961 | 0.840 | 0.731 |
| lmstudio-qwen3-0.6b dual@limit | 0.694 | 0.928 | 0.852 | 0.692 |
| lmstudio-qwen3-0.6b dual-b@limit | 0.661 | 0.928 | 0.852 | 0.731 |
| lmstudio-qwen3-0.6b dualz@limit | 0.756 | 0.956 | 0.825 | 0.731 |
| lmstudio-qwen3-0.6b dualq@limit | 0.594 | 0.944 | 0.786 | 0.538 |
| lmstudio-qwen3-0.6b ens@all | 0.722 | 0.961 | 0.842 | 0.731 |
| lmstudio-qwen3-0.6b ens@limit | 0.678 | 0.939 | 0.858 | 0.692 |
| lmstudio-nomic-v1.5 alone | 0.711 | 0.917 | 0.897 | 0.731 |
| lmstudio-nomic-v1.5 hybrid | 0.700 | 0.889 | 0.807 | 0.731 |
| lmstudio-nomic-v1.5 dual@limit | 0.672 | 0.889 | 0.795 | 0.692 |
| lmstudio-nomic-v1.5 dual-b@limit | 0.656 | 0.889 | 0.793 | 0.692 |
| lmstudio-nomic-v1.5 dualz@limit | 0.706 | 0.889 | 0.788 | 0.731 |
| lmstudio-nomic-v1.5 dualq@limit | 0.594 | 0.906 | 0.787 | 0.500 |
| lmstudio-nomic-v1.5 ens@all | 0.717 | 0.939 | 0.814 | 0.769 |
| lmstudio-nomic-v1.5 ens@limit | 0.667 | 0.928 | 0.818 | 0.731 |
| lmstudio-nomic-v1.5-noprefix alone | 0.728 | 0.939 | 0.862 | 0.769 |
| lmstudio-nomic-v1.5-noprefix hybrid | 0.728 | 0.939 | 0.800 | 0.769 |
| lmstudio-nomic-v1.5-noprefix dual@limit | 0.694 | 0.928 | 0.791 | 0.692 |
| lmstudio-nomic-v1.5-noprefix dual-b@limit | 0.678 | 0.928 | 0.787 | 0.692 |
| lmstudio-nomic-v1.5-noprefix dualz@limit | 0.744 | 0.928 | 0.801 | 0.731 |
| lmstudio-nomic-v1.5-noprefix dualq@limit | 0.583 | 0.928 | 0.784 | 0.462 |
| lmstudio-nomic-v1.5-noprefix ens@all | 0.717 | 0.939 | 0.824 | 0.808 |
| lmstudio-nomic-v1.5-noprefix ens@limit | 0.667 | 0.928 | 0.817 | 0.731 |

## EN vault, EN task + keywords

| Method | R@5 | R@30 | MRR | R@5 bge-only labels |
|---|---|---|---|---|
| fts5-porter | 0.828 | 0.978 | 0.896 | 0.885 |
| bge-small hybrid (today) | 0.939 | 0.989 | 0.967 | 0.962 |
| ollama-qwen3-0.6b alone | 0.911 | 1.000 | 0.973 | 0.962 |
| ollama-qwen3-0.6b hybrid | 0.933 | 1.000 | 0.983 | 0.962 |
| ollama-qwen3-0.6b dual@limit | 0.933 | 1.000 | 0.961 | 0.885 |
| ollama-qwen3-0.6b dual-b@limit | 0.894 | 1.000 | 0.961 | 0.885 |
| ollama-qwen3-0.6b dualz@limit | 0.944 | 1.000 | 0.967 | 0.962 |
| ollama-qwen3-0.6b dualq@limit | 0.872 | 1.000 | 0.916 | 0.885 |
| ollama-qwen3-0.6b ens@all | 0.944 | 1.000 | 0.967 | 0.962 |
| ollama-qwen3-0.6b ens@limit | 0.967 | 1.000 | 0.967 | 0.962 |
| lmstudio-qwen3-0.6b alone | 0.911 | 1.000 | 0.975 | 0.962 |
| lmstudio-qwen3-0.6b hybrid | 0.933 | 1.000 | 0.983 | 0.962 |
| lmstudio-qwen3-0.6b dual@limit | 0.933 | 1.000 | 0.961 | 0.885 |
| lmstudio-qwen3-0.6b dual-b@limit | 0.894 | 1.000 | 0.961 | 0.885 |
| lmstudio-qwen3-0.6b dualz@limit | 0.944 | 1.000 | 0.967 | 0.962 |
| lmstudio-qwen3-0.6b dualq@limit | 0.872 | 1.000 | 0.916 | 0.885 |
| lmstudio-qwen3-0.6b ens@all | 0.944 | 1.000 | 0.967 | 0.962 |
| lmstudio-qwen3-0.6b ens@limit | 0.967 | 1.000 | 0.967 | 0.962 |
| lmstudio-nomic-v1.5 alone | 0.861 | 0.978 | 0.967 | 0.923 |
| lmstudio-nomic-v1.5 hybrid | 0.900 | 0.989 | 0.967 | 0.923 |
| lmstudio-nomic-v1.5 dual@limit | 0.878 | 0.989 | 0.961 | 0.885 |
| lmstudio-nomic-v1.5 dual-b@limit | 0.878 | 0.989 | 0.961 | 0.885 |
| lmstudio-nomic-v1.5 dualz@limit | 0.939 | 0.989 | 0.967 | 0.962 |
| lmstudio-nomic-v1.5 dualq@limit | 0.889 | 0.978 | 0.917 | 0.885 |
| lmstudio-nomic-v1.5 ens@all | 0.928 | 0.989 | 0.967 | 0.962 |
| lmstudio-nomic-v1.5 ens@limit | 0.928 | 0.989 | 0.967 | 0.962 |
| lmstudio-nomic-v1.5-noprefix alone | 0.883 | 1.000 | 0.983 | 0.923 |
| lmstudio-nomic-v1.5-noprefix hybrid | 0.928 | 0.989 | 0.967 | 0.962 |
| lmstudio-nomic-v1.5-noprefix dual@limit | 0.906 | 1.000 | 0.961 | 0.846 |
| lmstudio-nomic-v1.5-noprefix dual-b@limit | 0.917 | 1.000 | 0.961 | 0.885 |
| lmstudio-nomic-v1.5-noprefix dualz@limit | 0.928 | 1.000 | 0.967 | 0.923 |
| lmstudio-nomic-v1.5-noprefix dualq@limit | 0.872 | 0.989 | 0.911 | 0.885 |
| lmstudio-nomic-v1.5-noprefix ens@all | 0.944 | 1.000 | 0.967 | 0.962 |
| lmstudio-nomic-v1.5-noprefix ens@limit | 0.956 | 1.000 | 0.967 | 0.962 |

## EN vault, raw ES tasks (cross-lingual)

| Method | R@5 | R@30 | MRR | R@5 bge-only labels |
|---|---|---|---|---|
| fts5-porter | 0.189 | 0.250 | 0.194 | 0.077 |
| bge-small hybrid (today) | 0.306 | 0.417 | 0.265 | 0.115 |
| ollama-qwen3-0.6b alone | 0.650 | 0.922 | 0.781 | 0.577 |
| ollama-qwen3-0.6b hybrid | 0.622 | 0.861 | 0.748 | 0.538 |
| ollama-qwen3-0.6b dual@limit | 0.472 | 0.661 | 0.594 | 0.115 |
| ollama-qwen3-0.6b dual-b@limit | 0.472 | 0.661 | 0.592 | 0.115 |
| ollama-qwen3-0.6b dualz@limit | 0.472 | 0.661 | 0.594 | 0.115 |
| ollama-qwen3-0.6b dualq@limit | 0.472 | 0.661 | 0.532 | 0.115 |
| ollama-qwen3-0.6b ens@all | 0.583 | 0.828 | 0.622 | 0.423 |
| ollama-qwen3-0.6b ens@limit | 0.478 | 0.633 | 0.529 | 0.115 |
| lmstudio-qwen3-0.6b alone | 0.650 | 0.917 | 0.777 | 0.577 |
| lmstudio-qwen3-0.6b hybrid | 0.611 | 0.872 | 0.747 | 0.538 |
| lmstudio-qwen3-0.6b dual@limit | 0.461 | 0.661 | 0.594 | 0.115 |
| lmstudio-qwen3-0.6b dual-b@limit | 0.461 | 0.661 | 0.592 | 0.115 |
| lmstudio-qwen3-0.6b dualz@limit | 0.472 | 0.661 | 0.594 | 0.115 |
| lmstudio-qwen3-0.6b dualq@limit | 0.472 | 0.661 | 0.532 | 0.115 |
| lmstudio-qwen3-0.6b ens@all | 0.572 | 0.828 | 0.621 | 0.385 |
| lmstudio-qwen3-0.6b ens@limit | 0.478 | 0.633 | 0.529 | 0.115 |
| lmstudio-nomic-v1.5 alone | 0.306 | 0.639 | 0.433 | 0.231 |
| lmstudio-nomic-v1.5 hybrid | 0.239 | 0.272 | 0.258 | 0.115 |
| lmstudio-nomic-v1.5 dual@limit | 0.239 | 0.272 | 0.244 | 0.115 |
| lmstudio-nomic-v1.5 dual-b@limit | 0.239 | 0.272 | 0.243 | 0.115 |
| lmstudio-nomic-v1.5 dualz@limit | 0.239 | 0.272 | 0.244 | 0.115 |
| lmstudio-nomic-v1.5 dualq@limit | 0.228 | 0.272 | 0.208 | 0.115 |
| lmstudio-nomic-v1.5 ens@all | 0.317 | 0.417 | 0.307 | 0.115 |
| lmstudio-nomic-v1.5 ens@limit | 0.317 | 0.417 | 0.306 | 0.115 |
| lmstudio-nomic-v1.5-noprefix alone | 0.400 | 0.656 | 0.510 | 0.346 |
| lmstudio-nomic-v1.5-noprefix hybrid | 0.306 | 0.344 | 0.340 | 0.192 |
| lmstudio-nomic-v1.5-noprefix dual@limit | 0.278 | 0.328 | 0.312 | 0.115 |
| lmstudio-nomic-v1.5-noprefix dual-b@limit | 0.278 | 0.328 | 0.312 | 0.115 |
| lmstudio-nomic-v1.5-noprefix dualz@limit | 0.278 | 0.328 | 0.312 | 0.115 |
| lmstudio-nomic-v1.5-noprefix dualq@limit | 0.267 | 0.328 | 0.289 | 0.115 |
| lmstudio-nomic-v1.5-noprefix ens@all | 0.328 | 0.444 | 0.344 | 0.115 |
| lmstudio-nomic-v1.5-noprefix ens@limit | 0.328 | 0.428 | 0.328 | 0.115 |

## ES vault, raw ES tasks

| Method | R@5 | R@30 | MRR | R@5 bge-only labels |
|---|---|---|---|---|
| fts5-porter | 0.556 | 0.706 | 0.738 | 0.423 |
| bge-small hybrid (today) | 0.578 | 0.783 | 0.748 | 0.462 |
| ollama-qwen3-0.6b alone | 0.706 | 0.939 | 0.781 | 0.692 |
| ollama-qwen3-0.6b hybrid | 0.672 | 0.939 | 0.804 | 0.692 |
| ollama-qwen3-0.6b dual@limit | 0.567 | 0.861 | 0.782 | 0.462 |
| ollama-qwen3-0.6b dual-b@limit | 0.583 | 0.844 | 0.781 | 0.500 |
| ollama-qwen3-0.6b dualz@limit | 0.594 | 0.861 | 0.791 | 0.462 |
| ollama-qwen3-0.6b dualq@limit | 0.556 | 0.861 | 0.799 | 0.423 |
| ollama-qwen3-0.6b ens@all | 0.611 | 0.900 | 0.768 | 0.615 |
| ollama-qwen3-0.6b ens@limit | 0.567 | 0.844 | 0.778 | 0.462 |
| lmstudio-qwen3-0.6b alone | 0.706 | 0.939 | 0.775 | 0.692 |
| lmstudio-qwen3-0.6b hybrid | 0.656 | 0.939 | 0.787 | 0.654 |
| lmstudio-qwen3-0.6b dual@limit | 0.567 | 0.861 | 0.766 | 0.462 |
| lmstudio-qwen3-0.6b dual-b@limit | 0.583 | 0.833 | 0.781 | 0.500 |
| lmstudio-qwen3-0.6b dualz@limit | 0.594 | 0.861 | 0.791 | 0.462 |
| lmstudio-qwen3-0.6b dualq@limit | 0.556 | 0.861 | 0.801 | 0.423 |
| lmstudio-qwen3-0.6b ens@all | 0.611 | 0.900 | 0.769 | 0.615 |
| lmstudio-qwen3-0.6b ens@limit | 0.567 | 0.844 | 0.778 | 0.462 |
| lmstudio-nomic-v1.5 alone | 0.506 | 0.772 | 0.640 | 0.346 |
| lmstudio-nomic-v1.5 hybrid | 0.556 | 0.800 | 0.706 | 0.462 |
| lmstudio-nomic-v1.5 dual@limit | 0.533 | 0.761 | 0.715 | 0.423 |
| lmstudio-nomic-v1.5 dual-b@limit | 0.533 | 0.733 | 0.701 | 0.462 |
| lmstudio-nomic-v1.5 dualz@limit | 0.533 | 0.767 | 0.731 | 0.423 |
| lmstudio-nomic-v1.5 dualq@limit | 0.539 | 0.783 | 0.743 | 0.423 |
| lmstudio-nomic-v1.5 ens@all | 0.583 | 0.789 | 0.696 | 0.462 |
| lmstudio-nomic-v1.5 ens@limit | 0.578 | 0.806 | 0.709 | 0.462 |
| lmstudio-nomic-v1.5-noprefix alone | 0.533 | 0.761 | 0.617 | 0.423 |
| lmstudio-nomic-v1.5-noprefix hybrid | 0.611 | 0.794 | 0.703 | 0.538 |
| lmstudio-nomic-v1.5-noprefix dual@limit | 0.533 | 0.750 | 0.710 | 0.423 |
| lmstudio-nomic-v1.5-noprefix dual-b@limit | 0.528 | 0.761 | 0.705 | 0.462 |
| lmstudio-nomic-v1.5-noprefix dualz@limit | 0.561 | 0.761 | 0.714 | 0.423 |
| lmstudio-nomic-v1.5-noprefix dualq@limit | 0.522 | 0.783 | 0.759 | 0.423 |
| lmstudio-nomic-v1.5-noprefix ens@all | 0.633 | 0.800 | 0.723 | 0.538 |
| lmstudio-nomic-v1.5-noprefix ens@limit | 0.561 | 0.800 | 0.716 | 0.462 |

## ES vault, ES task + keywords

| Method | R@5 | R@30 | MRR | R@5 bge-only labels |
|---|---|---|---|---|
| fts5-porter | 0.772 | 0.933 | 0.884 | 0.731 |
| bge-small hybrid (today) | 0.833 | 0.933 | 0.881 | 0.808 |
| ollama-qwen3-0.6b alone | 0.872 | 0.972 | 0.983 | 0.923 |
| ollama-qwen3-0.6b hybrid | 0.883 | 0.983 | 0.967 | 0.962 |
| ollama-qwen3-0.6b dual@limit | 0.817 | 0.972 | 0.922 | 0.731 |
| ollama-qwen3-0.6b dual-b@limit | 0.761 | 0.956 | 0.939 | 0.731 |
| ollama-qwen3-0.6b dualz@limit | 0.850 | 0.950 | 0.942 | 0.731 |
| ollama-qwen3-0.6b dualq@limit | 0.800 | 0.950 | 0.893 | 0.769 |
| ollama-qwen3-0.6b ens@all | 0.894 | 0.983 | 0.928 | 0.885 |
| ollama-qwen3-0.6b ens@limit | 0.850 | 0.983 | 0.908 | 0.808 |
| lmstudio-qwen3-0.6b alone | 0.872 | 0.972 | 0.983 | 0.923 |
| lmstudio-qwen3-0.6b hybrid | 0.894 | 0.983 | 0.967 | 0.962 |
| lmstudio-qwen3-0.6b dual@limit | 0.817 | 0.972 | 0.922 | 0.731 |
| lmstudio-qwen3-0.6b dual-b@limit | 0.761 | 0.956 | 0.939 | 0.731 |
| lmstudio-qwen3-0.6b dualz@limit | 0.850 | 0.950 | 0.942 | 0.731 |
| lmstudio-qwen3-0.6b dualq@limit | 0.800 | 0.950 | 0.893 | 0.769 |
| lmstudio-qwen3-0.6b ens@all | 0.883 | 0.983 | 0.928 | 0.846 |
| lmstudio-qwen3-0.6b ens@limit | 0.850 | 0.983 | 0.908 | 0.808 |
| lmstudio-nomic-v1.5 alone | 0.728 | 0.917 | 0.942 | 0.615 |
| lmstudio-nomic-v1.5 hybrid | 0.844 | 0.956 | 0.933 | 0.808 |
| lmstudio-nomic-v1.5 dual@limit | 0.778 | 0.933 | 0.905 | 0.654 |
| lmstudio-nomic-v1.5 dual-b@limit | 0.750 | 0.917 | 0.921 | 0.654 |
| lmstudio-nomic-v1.5 dualz@limit | 0.833 | 0.933 | 0.908 | 0.769 |
| lmstudio-nomic-v1.5 dualq@limit | 0.800 | 0.917 | 0.898 | 0.769 |
| lmstudio-nomic-v1.5 ens@all | 0.856 | 0.956 | 0.906 | 0.846 |
| lmstudio-nomic-v1.5 ens@limit | 0.822 | 0.933 | 0.886 | 0.731 |
| lmstudio-nomic-v1.5-noprefix alone | 0.739 | 0.872 | 0.950 | 0.615 |
| lmstudio-nomic-v1.5-noprefix hybrid | 0.828 | 0.956 | 0.950 | 0.808 |
| lmstudio-nomic-v1.5-noprefix dual@limit | 0.761 | 0.933 | 0.921 | 0.654 |
| lmstudio-nomic-v1.5-noprefix dual-b@limit | 0.733 | 0.900 | 0.938 | 0.654 |
| lmstudio-nomic-v1.5-noprefix dualz@limit | 0.828 | 0.933 | 0.925 | 0.808 |
| lmstudio-nomic-v1.5-noprefix dualq@limit | 0.783 | 0.906 | 0.899 | 0.769 |
| lmstudio-nomic-v1.5-noprefix ens@all | 0.856 | 0.972 | 0.911 | 0.846 |
| lmstudio-nomic-v1.5-noprefix ens@limit | 0.844 | 0.950 | 0.892 | 0.808 |

## mixed vault (half ES), raw ES tasks

| Method | R@5 | R@30 | MRR | R@5 bge-only labels |
|---|---|---|---|---|
| fts5-porter | 0.306 | 0.467 | 0.429 | 0.308 |
| bge-small hybrid (today) | 0.361 | 0.489 | 0.501 | 0.385 |
| ollama-qwen3-0.6b alone | 0.672 | 0.922 | 0.752 | 0.654 |
| ollama-qwen3-0.6b hybrid | 0.661 | 0.889 | 0.643 | 0.692 |
| ollama-qwen3-0.6b dual@limit | 0.389 | 0.750 | 0.571 | 0.385 |
| ollama-qwen3-0.6b dual-b@limit | 0.361 | 0.717 | 0.565 | 0.385 |
| ollama-qwen3-0.6b dualz@limit | 0.494 | 0.783 | 0.612 | 0.385 |
| ollama-qwen3-0.6b dualq@limit | 0.378 | 0.783 | 0.514 | 0.385 |
| ollama-qwen3-0.6b ens@all | 0.383 | 0.706 | 0.551 | 0.385 |
| ollama-qwen3-0.6b ens@limit | 0.350 | 0.617 | 0.532 | 0.385 |
| lmstudio-qwen3-0.6b alone | 0.672 | 0.922 | 0.754 | 0.654 |
| lmstudio-qwen3-0.6b hybrid | 0.661 | 0.889 | 0.643 | 0.692 |
| lmstudio-qwen3-0.6b dual@limit | 0.389 | 0.767 | 0.571 | 0.385 |
| lmstudio-qwen3-0.6b dual-b@limit | 0.361 | 0.717 | 0.566 | 0.385 |
| lmstudio-qwen3-0.6b dualz@limit | 0.478 | 0.783 | 0.611 | 0.385 |
| lmstudio-qwen3-0.6b dualq@limit | 0.367 | 0.772 | 0.515 | 0.346 |
| lmstudio-qwen3-0.6b ens@all | 0.383 | 0.706 | 0.551 | 0.385 |
| lmstudio-qwen3-0.6b ens@limit | 0.350 | 0.617 | 0.532 | 0.385 |
| lmstudio-nomic-v1.5 alone | 0.344 | 0.439 | 0.416 | 0.308 |
| lmstudio-nomic-v1.5 hybrid | 0.300 | 0.478 | 0.475 | 0.346 |
| lmstudio-nomic-v1.5 dual@limit | 0.339 | 0.506 | 0.466 | 0.385 |
| lmstudio-nomic-v1.5 dual-b@limit | 0.328 | 0.428 | 0.462 | 0.385 |
| lmstudio-nomic-v1.5 dualz@limit | 0.339 | 0.489 | 0.500 | 0.385 |
| lmstudio-nomic-v1.5 dualq@limit | 0.339 | 0.472 | 0.478 | 0.385 |
| lmstudio-nomic-v1.5 ens@all | 0.328 | 0.483 | 0.493 | 0.385 |
| lmstudio-nomic-v1.5 ens@limit | 0.328 | 0.483 | 0.491 | 0.385 |
| lmstudio-nomic-v1.5-noprefix alone | 0.328 | 0.461 | 0.445 | 0.346 |
| lmstudio-nomic-v1.5-noprefix hybrid | 0.317 | 0.506 | 0.508 | 0.346 |
| lmstudio-nomic-v1.5-noprefix dual@limit | 0.328 | 0.517 | 0.471 | 0.385 |
| lmstudio-nomic-v1.5-noprefix dual-b@limit | 0.300 | 0.489 | 0.469 | 0.385 |
| lmstudio-nomic-v1.5-noprefix dualz@limit | 0.328 | 0.517 | 0.489 | 0.385 |
| lmstudio-nomic-v1.5-noprefix dualq@limit | 0.317 | 0.500 | 0.481 | 0.385 |
| lmstudio-nomic-v1.5-noprefix ens@all | 0.328 | 0.522 | 0.498 | 0.385 |
| lmstudio-nomic-v1.5-noprefix ens@limit | 0.328 | 0.500 | 0.478 | 0.385 |

## mixed vault, raw EN tasks

| Method | R@5 | R@30 | MRR | R@5 bge-only labels |
|---|---|---|---|---|
| fts5-porter | 0.378 | 0.539 | 0.577 | 0.154 |
| bge-small hybrid (today) | 0.522 | 0.639 | 0.722 | 0.423 |
| ollama-qwen3-0.6b alone | 0.733 | 0.956 | 0.795 | 0.692 |
| ollama-qwen3-0.6b hybrid | 0.700 | 0.900 | 0.781 | 0.654 |
| ollama-qwen3-0.6b dual@limit | 0.622 | 0.756 | 0.750 | 0.462 |
| ollama-qwen3-0.6b dual-b@limit | 0.622 | 0.756 | 0.733 | 0.462 |
| ollama-qwen3-0.6b dualz@limit | 0.606 | 0.756 | 0.722 | 0.462 |
| ollama-qwen3-0.6b dualq@limit | 0.550 | 0.783 | 0.648 | 0.385 |
| ollama-qwen3-0.6b ens@all | 0.650 | 0.900 | 0.754 | 0.577 |
| ollama-qwen3-0.6b ens@limit | 0.594 | 0.756 | 0.744 | 0.462 |
| lmstudio-qwen3-0.6b alone | 0.722 | 0.956 | 0.812 | 0.692 |
| lmstudio-qwen3-0.6b hybrid | 0.694 | 0.900 | 0.783 | 0.692 |
| lmstudio-qwen3-0.6b dual@limit | 0.622 | 0.756 | 0.750 | 0.462 |
| lmstudio-qwen3-0.6b dual-b@limit | 0.622 | 0.756 | 0.733 | 0.462 |
| lmstudio-qwen3-0.6b dualz@limit | 0.606 | 0.756 | 0.722 | 0.462 |
| lmstudio-qwen3-0.6b dualq@limit | 0.550 | 0.783 | 0.653 | 0.385 |
| lmstudio-qwen3-0.6b ens@all | 0.650 | 0.900 | 0.754 | 0.577 |
| lmstudio-qwen3-0.6b ens@limit | 0.594 | 0.756 | 0.744 | 0.462 |
| lmstudio-nomic-v1.5 alone | 0.522 | 0.806 | 0.740 | 0.423 |
| lmstudio-nomic-v1.5 hybrid | 0.550 | 0.683 | 0.676 | 0.385 |
| lmstudio-nomic-v1.5 dual@limit | 0.544 | 0.650 | 0.697 | 0.462 |
| lmstudio-nomic-v1.5 dual-b@limit | 0.528 | 0.650 | 0.690 | 0.462 |
| lmstudio-nomic-v1.5 dualz@limit | 0.533 | 0.661 | 0.684 | 0.385 |
| lmstudio-nomic-v1.5 dualq@limit | 0.517 | 0.661 | 0.646 | 0.385 |
| lmstudio-nomic-v1.5 ens@all | 0.594 | 0.717 | 0.697 | 0.462 |
| lmstudio-nomic-v1.5 ens@limit | 0.572 | 0.672 | 0.708 | 0.462 |
| lmstudio-nomic-v1.5-noprefix alone | 0.506 | 0.839 | 0.765 | 0.385 |
| lmstudio-nomic-v1.5-noprefix hybrid | 0.528 | 0.744 | 0.738 | 0.423 |
| lmstudio-nomic-v1.5-noprefix dual@limit | 0.511 | 0.689 | 0.725 | 0.462 |
| lmstudio-nomic-v1.5-noprefix dual-b@limit | 0.511 | 0.689 | 0.707 | 0.462 |
| lmstudio-nomic-v1.5-noprefix dualz@limit | 0.500 | 0.700 | 0.712 | 0.385 |
| lmstudio-nomic-v1.5-noprefix dualq@limit | 0.467 | 0.700 | 0.615 | 0.385 |
| lmstudio-nomic-v1.5-noprefix ens@all | 0.594 | 0.744 | 0.718 | 0.462 |
| lmstudio-nomic-v1.5-noprefix ens@limit | 0.572 | 0.700 | 0.723 | 0.462 |

## Summary: R@5 (R@5 on bge-only labels)

| Method | EN vault, raw EN tasks | EN vault, EN task + keywords | EN vault, raw ES tasks (cross-lingual) | ES vault, raw ES tasks | ES vault, ES task + keywords | mixed vault (half ES), raw ES tasks | mixed vault, raw EN tasks |
|---|---|---|---|---|---|---|---|
| fts5-porter | 0.57 (0.46) | 0.83 (0.88) | 0.19 (0.08) | 0.56 (0.42) | 0.77 (0.73) | 0.31 (0.31) | 0.38 (0.15) |
| bge-small hybrid (today) | 0.69 (0.73) | 0.94 (0.96) | 0.31 (0.12) | 0.58 (0.46) | 0.83 (0.81) | 0.36 (0.38) | 0.52 (0.42) |
| ollama-qwen3-0.6b hybrid | 0.71 (0.73) | 0.93 (0.96) | 0.62 (0.54) | 0.67 (0.69) | 0.88 (0.96) | 0.66 (0.69) | 0.70 (0.65) |
| ollama-qwen3-0.6b dual@limit | 0.68 (0.69) | 0.93 (0.88) | 0.47 (0.12) | 0.57 (0.46) | 0.82 (0.73) | 0.39 (0.38) | 0.62 (0.46) |
| ollama-qwen3-0.6b dualz@limit | 0.72 (0.73) | 0.94 (0.96) | 0.47 (0.12) | 0.59 (0.46) | 0.85 (0.73) | 0.49 (0.38) | 0.61 (0.46) |
| ollama-qwen3-0.6b dualq@limit | 0.59 (0.54) | 0.87 (0.88) | 0.47 (0.12) | 0.56 (0.42) | 0.80 (0.77) | 0.38 (0.38) | 0.55 (0.38) |
| ollama-qwen3-0.6b ens@all | 0.72 (0.73) | 0.94 (0.96) | 0.58 (0.42) | 0.61 (0.62) | 0.89 (0.88) | 0.38 (0.38) | 0.65 (0.58) |
| ollama-qwen3-0.6b ens@limit | 0.68 (0.69) | 0.97 (0.96) | 0.48 (0.12) | 0.57 (0.46) | 0.85 (0.81) | 0.35 (0.38) | 0.59 (0.46) |
| lmstudio-qwen3-0.6b hybrid | 0.71 (0.73) | 0.93 (0.96) | 0.61 (0.54) | 0.66 (0.65) | 0.89 (0.96) | 0.66 (0.69) | 0.69 (0.69) |
| lmstudio-qwen3-0.6b dual@limit | 0.69 (0.69) | 0.93 (0.88) | 0.46 (0.12) | 0.57 (0.46) | 0.82 (0.73) | 0.39 (0.38) | 0.62 (0.46) |
| lmstudio-qwen3-0.6b dualz@limit | 0.76 (0.73) | 0.94 (0.96) | 0.47 (0.12) | 0.59 (0.46) | 0.85 (0.73) | 0.48 (0.38) | 0.61 (0.46) |
| lmstudio-qwen3-0.6b dualq@limit | 0.59 (0.54) | 0.87 (0.88) | 0.47 (0.12) | 0.56 (0.42) | 0.80 (0.77) | 0.37 (0.35) | 0.55 (0.38) |
| lmstudio-qwen3-0.6b ens@all | 0.72 (0.73) | 0.94 (0.96) | 0.57 (0.38) | 0.61 (0.62) | 0.88 (0.85) | 0.38 (0.38) | 0.65 (0.58) |
| lmstudio-qwen3-0.6b ens@limit | 0.68 (0.69) | 0.97 (0.96) | 0.48 (0.12) | 0.57 (0.46) | 0.85 (0.81) | 0.35 (0.38) | 0.59 (0.46) |
| lmstudio-nomic-v1.5 hybrid | 0.70 (0.73) | 0.90 (0.92) | 0.24 (0.12) | 0.56 (0.46) | 0.84 (0.81) | 0.30 (0.35) | 0.55 (0.38) |
| lmstudio-nomic-v1.5 dual@limit | 0.67 (0.69) | 0.88 (0.88) | 0.24 (0.12) | 0.53 (0.42) | 0.78 (0.65) | 0.34 (0.38) | 0.54 (0.46) |
| lmstudio-nomic-v1.5 dualz@limit | 0.71 (0.73) | 0.94 (0.96) | 0.24 (0.12) | 0.53 (0.42) | 0.83 (0.77) | 0.34 (0.38) | 0.53 (0.38) |
| lmstudio-nomic-v1.5 dualq@limit | 0.59 (0.50) | 0.89 (0.88) | 0.23 (0.12) | 0.54 (0.42) | 0.80 (0.77) | 0.34 (0.38) | 0.52 (0.38) |
| lmstudio-nomic-v1.5 ens@all | 0.72 (0.77) | 0.93 (0.96) | 0.32 (0.12) | 0.58 (0.46) | 0.86 (0.85) | 0.33 (0.38) | 0.59 (0.46) |
| lmstudio-nomic-v1.5 ens@limit | 0.67 (0.73) | 0.93 (0.96) | 0.32 (0.12) | 0.58 (0.46) | 0.82 (0.73) | 0.33 (0.38) | 0.57 (0.46) |
| lmstudio-nomic-v1.5-noprefix hybrid | 0.73 (0.77) | 0.93 (0.96) | 0.31 (0.19) | 0.61 (0.54) | 0.83 (0.81) | 0.32 (0.35) | 0.53 (0.42) |
| lmstudio-nomic-v1.5-noprefix dual@limit | 0.69 (0.69) | 0.91 (0.85) | 0.28 (0.12) | 0.53 (0.42) | 0.76 (0.65) | 0.33 (0.38) | 0.51 (0.46) |
| lmstudio-nomic-v1.5-noprefix dualz@limit | 0.74 (0.73) | 0.93 (0.92) | 0.28 (0.12) | 0.56 (0.42) | 0.83 (0.81) | 0.33 (0.38) | 0.50 (0.38) |
| lmstudio-nomic-v1.5-noprefix dualq@limit | 0.58 (0.46) | 0.87 (0.88) | 0.27 (0.12) | 0.52 (0.42) | 0.78 (0.77) | 0.32 (0.38) | 0.47 (0.38) |
| lmstudio-nomic-v1.5-noprefix ens@all | 0.72 (0.81) | 0.94 (0.96) | 0.33 (0.12) | 0.63 (0.54) | 0.86 (0.85) | 0.33 (0.38) | 0.59 (0.46) |
| lmstudio-nomic-v1.5-noprefix ens@limit | 0.67 (0.73) | 0.96 (0.96) | 0.33 (0.12) | 0.56 (0.46) | 0.84 (0.81) | 0.33 (0.38) | 0.57 (0.46) |

## ollama-qwen3-0.6b vs lmstudio-qwen3-0.6b: cosine of the same text's vectors

| Set | Texts | Min | Median |
|---|---|---|---|
| docs_en | 200 | 0.9990 | 0.9998 |
| docs_es | 200 | 0.9990 | 0.9998 |
| q_agent | 30 | 0.9989 | 0.9998 |
| q_es | 30 | 0.9991 | 0.9998 |
| q_es_agent | 30 | 0.9994 | 0.9998 |
| q_original | 30 | 0.9995 | 0.9998 |

## Other measurements (12 Dec 2026, by hand, not by this script)

- `FUNES_LIVE_LMSTUDIO=1 FUNES_LMSTUDIO_BASE=http://127.0.0.1:1235/v1 FUNES_LIVE_OUT=… swift test --package-path Packages/FunesCore --filter liveLMStudioQwen3Calibration` wrote: `dims 1024 vault 0.24 retrieval 0.29 tokens 0` (passed in 4.8 s).
- `POST /v1/embeddings` with `text-embedding-qwen3-embedding-0.6b` answers `"usage": {"prompt_tokens": 0, "total_tokens": 0}`; `POST /v1/chat/completions` with `qwen/qwen4-35b-a3b` answers `{"prompt_tokens": 24, "completion_tokens": 20, "total_tokens": 44, "completion_tokens_details": {"reasoning_tokens": 19}}` and a `reasoning_content` field next to `content`.
