// kat-miner - standalone RandomX CPU miner for the KAT testnet.
//
// Real mining, no simulation: it asks YOUR katd node for a block
// template (getblocktemplate), builds the coinbase paying YOUR
// address, searches the 80-byte header nonce space with RandomX
// across N threads, and submits a found block back to your node
// (submitblock). The node validates proof-of-work exactly as it
// does for any peer block. This program never touches your wallet
// keys, never moves coins, and never stops the node.
//
// KAT PoW (see node src/randomx_pow.h): PoW hash =
// RandomX(seed_key, 80-byte pure header), compared little-endian
// against the nBits target. KAT consensus uses a FIXED seed key:
// the genesis block hash at EVERY height. There is no 2048-block
// seed epoch (that was a bug: blocks found at height >= 2048 under
// an epoch seed fail node PoW validation). XMRig cannot mine KAT as-is (Monero blob/stratum);
// this miner speaks KAT's template + header format directly.
//
// Modes:
//   --light  256 MB RandomX cache, shared by all threads (default)
//   --full   ~2.1 GB dataset, much faster per thread; needs RAM
// Hash output is identical in both modes; only speed differs.
//
// Build (Windows, static): see miner/BUILD-MINER.txt
// License: MIT, same as the KAT node.

#include <algorithm>
#include <atomic>
#include <cmath>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <thread>
#include <vector>

#include <randomx.h>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#else
#include <arpa/inet.h>
#include <netdb.h>
#include <signal.h>
#include <sys/socket.h>
#include <unistd.h>
#endif

// ---------------------------------------------------------------- util
static std::atomic<bool> g_quit{false};
#ifdef _WIN32
static BOOL WINAPI CtrlHandler(DWORD) { g_quit = true; return TRUE; }
#else
static void SigHandler(int) { g_quit = true; }
#endif

static std::string HexEncode(const unsigned char* p, size_t n) {
    static const char* d = "0123456789abcdef";
    std::string s; s.reserve(n * 2);
    for (size_t i = 0; i < n; ++i) { s += d[p[i] >> 4]; s += d[p[i] & 15]; }
    return s;
}
static bool HexDecode(const std::string& hex, std::vector<unsigned char>& out) {
    if (hex.size() % 2) return false;
    out.clear(); out.reserve(hex.size() / 2);
    auto val = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    };
    for (size_t i = 0; i < hex.size(); i += 2) {
        int hi = val(hex[i]), lo = val(hex[i + 1]);
        if (hi < 0 || lo < 0) return false;
        out.push_back((unsigned char)((hi << 4) | lo));
    }
    return true;
}
static void AppendLE32(std::vector<unsigned char>& v, uint32_t x) {
    v.push_back(x & 0xff); v.push_back((x >> 8) & 0xff);
    v.push_back((x >> 16) & 0xff); v.push_back((x >> 24) & 0xff);
}
static void AppendLE64(std::vector<unsigned char>& v, uint64_t x) {
    for (int i = 0; i < 8; ++i) v.push_back((x >> (8 * i)) & 0xff);
}
static void AppendVarInt(std::vector<unsigned char>& v, uint64_t x) {
    if (x < 0xfd) v.push_back((unsigned char)x);
    else if (x <= 0xffff) { v.push_back(0xfd); v.push_back(x & 0xff); v.push_back((x >> 8) & 0xff); }
    else if (x <= 0xffffffffULL) { v.push_back(0xfe); AppendLE32(v, (uint32_t)x); }
    else { v.push_back(0xff); AppendLE64(v, x); }
}
static std::string Base64(const std::string& in) {
    static const char* t = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    for (size_t i = 0; i < in.size(); i += 3) {
        int rem = (int)std::min<size_t>(3, in.size() - i);
        uint32_t v = 0;
        for (int j = 0; j < 3; ++j) v = (v << 8) | (j < rem ? (unsigned char)in[i + j] : 0);
        out += t[(v >> 18) & 63]; out += t[(v >> 12) & 63];
        out += rem > 1 ? t[(v >> 6) & 63] : '=';
        out += rem > 2 ? t[v & 63] : '=';
    }
    return out;
}

// ------------------------------------------------------------- SHA-256
// Compact public-domain-style implementation (FIPS 180-4), needed
// for coinbase txid + merkle root. Verified against node txids in
// the local proof (submitted blocks accepted by katd).
struct Sha256 {
    uint32_t h[8]{0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19};
    uint64_t len = 0; unsigned char buf[64]; size_t buflen = 0;
    static uint32_t rotr(uint32_t x, int n) { return (x >> n) | (x << (32 - n)); }
    void Block(const unsigned char* p) {
        static const uint32_t K[64] = {
            0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
            0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
            0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
            0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
            0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
            0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
            0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
            0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2};
        uint32_t w[64];
        for (int i = 0; i < 16; ++i)
            w[i] = (p[i*4] << 24) | (p[i*4+1] << 16) | (p[i*4+2] << 8) | p[i*4+3];
        for (int i = 16; i < 64; ++i) {
            uint32_t s0 = rotr(w[i-15],7) ^ rotr(w[i-15],18) ^ (w[i-15] >> 3);
            uint32_t s1 = rotr(w[i-2],17) ^ rotr(w[i-2],19) ^ (w[i-2] >> 10);
            w[i] = w[i-16] + s0 + w[i-7] + s1;
        }
        uint32_t a=h[0],b=h[1],c=h[2],d=h[3],e=h[4],f=h[5],g=h[6],hh=h[7];
        for (int i = 0; i < 64; ++i) {
            uint32_t S1 = rotr(e,6) ^ rotr(e,11) ^ rotr(e,25);
            uint32_t ch = (e & f) ^ (~e & g);
            uint32_t t1 = hh + S1 + ch + K[i] + w[i];
            uint32_t S0 = rotr(a,2) ^ rotr(a,13) ^ rotr(a,22);
            uint32_t mj = (a & b) ^ (a & c) ^ (b & c);
            uint32_t t2 = S0 + mj;
            hh=g; g=f; f=e; e=d+t1; d=c; c=b; b=a; a=t1+t2;
        }
        h[0]+=a;h[1]+=b;h[2]+=c;h[3]+=d;h[4]+=e;h[5]+=f;h[6]+=g;h[7]+=hh;
    }
    void Update(const unsigned char* p, size_t n) {
        len += n;
        while (n) {
            size_t take = std::min(n, 64 - buflen);
            std::memcpy(buf + buflen, p, take); buflen += take; p += take; n -= take;
            if (buflen == 64) { Block(buf); buflen = 0; }
        }
    }
    void Final(unsigned char out[32]) {
        uint64_t bits = len * 8;
        unsigned char pad = 0x80; Update(&pad, 1); len -= 1;
        unsigned char zero = 0;
        while (buflen != 56) { Update(&zero, 1); len -= 1; }
        unsigned char lb[8];
        for (int i = 0; i < 8; ++i) lb[i] = (bits >> (56 - 8 * i)) & 0xff;
        // feed length without touching len accounting further
        std::memcpy(buf + 56, lb, 8); Block(buf);
        for (int i = 0; i < 8; ++i) {
            out[i*4] = (h[i] >> 24) & 0xff; out[i*4+1] = (h[i] >> 16) & 0xff;
            out[i*4+2] = (h[i] >> 8) & 0xff; out[i*4+3] = h[i] & 0xff;
        }
    }
};
static void Sha256d(const unsigned char* p, size_t n, unsigned char out[32]) {
    unsigned char tmp[32];
    Sha256 a; a.Update(p, n); a.Final(tmp);
    Sha256 b; b.Update(tmp, 32); b.Final(out);
}

// ----------------------------------------------------------------- RPC
struct Rpc {
    std::string host = "127.0.0.1";
    int port = 19332;
    std::string auth; // base64 cookie contents
    bool Call(const std::string& method, const std::string& params_json, std::string& response) {
        std::string body = "{\"jsonrpc\":\"1.0\",\"id\":\"kat-miner\",\"method\":\"" + method +
                           "\",\"params\":" + params_json + "}";
        std::string req = "POST / HTTP/1.1\r\nHost: " + host + "\r\n"
                          "Authorization: Basic " + auth + "\r\n"
                          "Content-Type: application/json\r\n"
                          "Content-Length: " + std::to_string(body.size()) + "\r\n"
                          "Connection: close\r\n\r\n" + body;
#ifdef _WIN32
        SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
        if (s == INVALID_SOCKET) return false;
#else
        int s = socket(AF_INET, SOCK_STREAM, 0);
        if (s < 0) return false;
#endif
        sockaddr_in addr{}; addr.sin_family = AF_INET;
        addr.sin_port = htons((uint16_t)port);
        inet_pton(AF_INET, host.c_str(), &addr.sin_addr);
        bool ok = connect(s, (sockaddr*)&addr, sizeof(addr)) == 0;
        if (ok) {
            size_t sent = 0;
            while (sent < req.size()) {
                int n = send(s, req.data() + sent, (int)(req.size() - sent), 0);
                if (n <= 0) { ok = false; break; }
                sent += (size_t)n;
            }
        }
        response.clear();
        if (ok) {
            char buf[16384];
            for (;;) {
                int n = recv(s, buf, sizeof(buf), 0);
                if (n <= 0) break;
                response.append(buf, (size_t)n);
            }
        }
#ifdef _WIN32
        closesocket(s);
#else
        close(s);
#endif
        if (!ok) return false;
        size_t pos = response.find("\r\n\r\n");
        if (pos == std::string::npos) return false;
        response = response.substr(pos + 4);
        return true;
    }
};

// Minimal JSON field extraction for the node's own RPC replies.
// (Not a general parser; keys we need are unique in these replies.)
static bool JsonString(const std::string& j, const std::string& key, std::string& out) {
    std::string pat = "\"" + key + "\"";
    size_t p = j.find(pat);
    if (p == std::string::npos) return false;
    p = j.find('"', j.find(':', p + pat.size()) + 1);
    if (p == std::string::npos) return false;
    size_t e = j.find('"', p + 1);
    if (e == std::string::npos) return false;
    out = j.substr(p + 1, e - p - 1);
    return true;
}
static bool JsonInt(const std::string& j, const std::string& key, int64_t& out) {
    std::string pat = "\"" + key + "\"";
    size_t p = j.find(pat);
    if (p == std::string::npos) return false;
    p = j.find(':', p + pat.size());
    if (p == std::string::npos) return false;
    out = std::strtoll(j.c_str() + p + 1, nullptr, 10);
    return true;
}
static bool RpcError(const std::string& j) {
    size_t p = j.find("\"error\"");
    if (p == std::string::npos) return true;
    p = j.find(':', p);
    if (p == std::string::npos) return true;
    while (++p < j.size() && (j[p] == ' ' || j[p] == '\t')) {}
    return j.compare(p, 4, "null") != 0;
}

// -------------------------------------------------------------- template
struct Template {
    int64_t height = 0, version = 4, curtime = 0, coinbase_value = 0;
    std::string prev_hash_hex, bits_hex, target_hex, witness_commitment_hex;
    std::vector<std::string> tx_data_hex;   // serialized txs, in order
    std::vector<std::string> tx_id_hex;     // display txids, in order
};

static bool FetchTemplate(Rpc& rpc, Template& t) {
    std::string r;
    if (!rpc.Call("getblocktemplate", "[{\"rules\":[\"segwit\"]}]", r) || RpcError(r)) return false;
    if (!JsonInt(r, "height", t.height)) return false;
    JsonInt(r, "version", t.version);
    JsonInt(r, "curtime", t.curtime);
    JsonInt(r, "coinbasevalue", t.coinbase_value);
    if (!JsonString(r, "previousblockhash", t.prev_hash_hex)) return false;
    if (!JsonString(r, "bits", t.bits_hex)) return false;
    if (!JsonString(r, "target", t.target_hex)) return false;
    t.witness_commitment_hex.clear();
    JsonString(r, "default_witness_commitment", t.witness_commitment_hex);
    t.tx_data_hex.clear(); t.tx_id_hex.clear();
    size_t tp = r.find("\"transactions\"");
    if (tp != std::string::npos) {
        size_t end = r.find("\"coinbaseaux\"", tp);
        std::string seg = r.substr(tp, end == std::string::npos ? std::string::npos : end - tp);
        size_t p = 0;
        while (true) {
            std::string data, txid;
            size_t dp = seg.find("\"data\"", p);
            if (dp == std::string::npos) break;
            if (!JsonString(seg.substr(dp), "data", data)) break;
            if (!JsonString(seg.substr(dp), "txid", txid)) break;
            t.tx_data_hex.push_back(data);
            t.tx_id_hex.push_back(txid);
            p = dp + 6;
        }
    }
    return true;
}

// Coinbase paying script_pubkey, BIP34 height + extranonce in scriptSig.
// Returns stripped (txid) serialization; witness form in `witness_out`
// when a witness commitment output is present.
static void BuildCoinbase(const Template& t, const std::vector<unsigned char>& script_pubkey,
                          uint64_t extranonce,
                          std::vector<unsigned char>& stripped,
                          std::vector<unsigned char>& witness_form) {
    std::vector<unsigned char> script_sig;
    // BIP34 height exactly as node CScript() << nHeight encodes it:
    // heights 1..16 are single OP_1..OP_16 bytes (0x51..0x60),
    // larger heights are a minimal CScriptNum data push.
    if (t.height >= 1 && t.height <= 16) {
        script_sig.push_back((unsigned char)(0x50 + t.height));
    } else {
        int64_t h = t.height;
        std::vector<unsigned char> num;
        while (h > 0) { num.push_back(h & 0xff); h >>= 8; }
        if (!num.empty() && (num.back() & 0x80)) num.push_back(0);
        script_sig.push_back((unsigned char)num.size());
        script_sig.insert(script_sig.end(), num.begin(), num.end());
    }
    script_sig.push_back(8); // push 8-byte extranonce
    AppendLE64(script_sig, extranonce);
    const char* tag = "/KAT/";
    script_sig.push_back(5);
    script_sig.insert(script_sig.end(), tag, tag + 5);

    std::vector<unsigned char> commitment;
    bool has_commitment = !t.witness_commitment_hex.empty() &&
                          HexDecode(t.witness_commitment_hex, commitment);

    auto build = [&](bool witness) {
        std::vector<unsigned char> tx;
        AppendLE32(tx, 2); // tx version
        if (witness) { tx.push_back(0x00); tx.push_back(0x01); }
        AppendVarInt(tx, 1);                    // 1 input
        tx.insert(tx.end(), 32, 0);             // null prevout hash
        AppendLE32(tx, 0xffffffff);             // null prevout index
        AppendVarInt(tx, script_sig.size());
        tx.insert(tx.end(), script_sig.begin(), script_sig.end());
        AppendLE32(tx, 0xffffffff);             // sequence
        AppendVarInt(tx, has_commitment ? 2 : 1);
        AppendLE64(tx, (uint64_t)t.coinbase_value);
        AppendVarInt(tx, script_pubkey.size());
        tx.insert(tx.end(), script_pubkey.begin(), script_pubkey.end());
        if (has_commitment) {
            AppendLE64(tx, 0);
            AppendVarInt(tx, commitment.size());
            tx.insert(tx.end(), commitment.begin(), commitment.end());
        }
        if (witness) { // witness reserved value: 32 zero bytes
            AppendVarInt(tx, 1);
            AppendVarInt(tx, 32);
            tx.insert(tx.end(), 32, 0);
        }
        AppendLE32(tx, 0); // locktime
        return tx;
    };
    stripped = build(false);
    witness_form = has_commitment ? build(true) : stripped;
}

static std::vector<unsigned char> MerkleRoot(const Template& t,
                                             const std::vector<unsigned char>& coinbase_stripped) {
    std::vector<std::vector<unsigned char>> level;
    {
        unsigned char h[32];
        Sha256d(coinbase_stripped.data(), coinbase_stripped.size(), h);
        level.emplace_back(h, h + 32);
    }
    for (const std::string& txid : t.tx_id_hex) {
        std::vector<unsigned char> b;
        HexDecode(txid, b);                       // display order
        level.emplace_back(b.rbegin(), b.rend()); // internal order
    }
    while (level.size() > 1) {
        if (level.size() % 2) level.push_back(level.back());
        std::vector<std::vector<unsigned char>> next;
        for (size_t i = 0; i < level.size(); i += 2) {
            std::vector<unsigned char> cat = level[i];
            cat.insert(cat.end(), level[i + 1].begin(), level[i + 1].end());
            unsigned char h[32];
            Sha256d(cat.data(), cat.size(), h);
            next.emplace_back(h, h + 32);
        }
        level = std::move(next);
    }
    return level[0];
}

// ------------------------------------------------------------------ main
// Fixed genesis-hash RandomX key at every height (canonical KAT
// consensus, verified h2047/2048/4096/100000 in node regression
// vectors). Never reintroduce Monero-style seed epochs.
static int64_t SeedHeightFor(int64_t /*height*/) {
    return 0;
}
static bool HashMeetsTarget(const unsigned char hash[32], const unsigned char target_le[32]) {
    for (int i = 31; i >= 0; --i) {
        if (hash[i] < target_le[i]) return true;
        if (hash[i] > target_le[i]) return false;
    }
    return true; // equal
}
static double ExpectedHashes(const std::string& target_hex) {
    // ~2^256 / target, via leading hex digits
    size_t first = target_hex.find_first_not_of('0');
    if (first == std::string::npos) return 1.0;
    std::string sig = target_hex.substr(first, 15);
    long double m = 0;
    for (char c : sig) {
        int v = (c >= '0' && c <= '9') ? c - '0' : (c >= 'a' && c <= 'f') ? c - 'a' + 10 : c - 'A' + 10;
        m = m * 16 + v;
    }
    int hex_digits_total = (int)(target_hex.size() - first);
    long double log2_target = (hex_digits_total - (int)sig.size()) * 4.0L +
                              log2l(m);
    return (double)powl(2.0L, 256.0L - log2_target);
}

int main(int argc, char** argv) {
    std::string address, cookie_path;
    int threads = 0, rpc_port = 19332;
    bool full_mem = false;
    int64_t max_blocks = 0;
    for (int i = 1; i < argc; ++i) {
        std::string a = argv[i];
        auto next = [&]() -> std::string { return i + 1 < argc ? argv[++i] : ""; };
        if (a == "--address") address = next();
        else if (a == "--threads") threads = std::atoi(next().c_str());
        else if (a == "--rpcport") rpc_port = std::atoi(next().c_str());
        else if (a == "--cookie") cookie_path = next();
        else if (a == "--full") full_mem = true;
        else if (a == "--light") full_mem = false;
        else if (a == "--max-blocks") max_blocks = std::atoll(next().c_str());
        else if (a == "--help" || a == "-h") {
            std::printf("kat-miner --address tkat1... [--threads N] [--full|--light]\n"
                        "          [--rpcport 19332] [--cookie path-to-.cookie]\n"
                        "Mines KAT testnet blocks to your address via your local katd.\n"
                        "Ctrl+C stops mining. The node is never stopped.\n");
            return 0;
        } else {
            std::printf("Unknown argument: %s (try --help)\n", a.c_str());
            return 2;
        }
    }
    if (address.empty()) {
        std::printf("ERROR: --address is required (your tkat1... address).\n");
        return 2;
    }
    unsigned cores = std::thread::hardware_concurrency();
    if (cores == 0) cores = 4;
    if (threads <= 0) threads = (int)cores > 1 ? (int)cores - 1 : 1;
    if (threads > 64) threads = 64;

#ifdef _WIN32
    WSADATA wsa; WSAStartup(MAKEWORD(2, 2), &wsa);
    SetConsoleCtrlHandler(CtrlHandler, TRUE);
#else
    signal(SIGINT, SigHandler);
    signal(SIGTERM, SigHandler);
#endif

    Rpc rpc; rpc.port = rpc_port;
    if (!cookie_path.empty()) {
        FILE* f = std::fopen(cookie_path.c_str(), "rb");
        if (!f) {
            std::printf("ERROR: cannot read cookie file: %s\n"
                        "Is the seed node running (1-START-SEED.bat)?\n", cookie_path.c_str());
            return 1;
        }
        char buf[512] = {0};
        size_t n = std::fread(buf, 1, sizeof(buf) - 1, f);
        std::fclose(f);
        std::string cookie(buf, n);
        while (!cookie.empty() && (cookie.back() == '\n' || cookie.back() == '\r' ||
                                   cookie.back() == ' ' || cookie.back() == '\t'))
            cookie.pop_back();
        rpc.auth = Base64(cookie);
    }

    // Validate address with the node itself; get its scriptPubKey.
    std::vector<unsigned char> script_pubkey;
    {
        std::string r;
        if (!rpc.Call("validateaddress", "[\"" + address + "\"]", r)) {
            std::printf("ERROR: node not answering on 127.0.0.1:%d.\n"
                        "Start the seed first (1-START-SEED.bat), wait for SUCCESS.\n", rpc_port);
            return 1;
        }
        if (RpcError(r) || r.find("\"isvalid\": true") == std::string::npos &&
                            r.find("\"isvalid\":true") == std::string::npos) {
            std::printf("ERROR: node says this is not a valid address for this chain: %s\n"
                        "Testnet addresses start with tkat1. Nothing mined.\n", address.c_str());
            return 1;
        }
        std::string spk;
        if (!JsonString(r, "scriptPubKey", spk) || !HexDecode(spk, script_pubkey)) {
            std::printf("ERROR: could not get scriptPubKey for address.\n");
            return 1;
        }
    }
    if (address.rfind("tkat1", 0) != 0)
        std::printf("NOTE: address does not start with tkat1 (regtest/other chain?).\n");

    std::printf("==========================================================\n");
    std::printf(" KAT MINER - RandomX CPU mining on YOUR testnet node\n");
    std::printf(" Mining to : %s\n", address.c_str());
    std::printf(" Threads   : %d of %u cores (1 core left for Windows/node)\n", threads, cores);
    std::printf(" Mode      : %s\n", full_mem ? "FULL dataset (~2.1 GB RAM, faster)"
                                                : "LIGHT cache (256 MB RAM)");
    std::printf(" Reward    : 12.375 KAT/block, spendable after 100 confirmations\n");
    std::printf(" Testnet coins have NO value. Ctrl+C stops mining only.\n");
    std::printf("==========================================================\n");
    std::fflush(stdout);

    randomx_flags base_flags = randomx_get_flags();
    randomx_cache* cache = nullptr;
    randomx_dataset* dataset = nullptr;
    std::vector<unsigned char> current_seed;
    int64_t blocks_found = 0;
    std::atomic<uint64_t> total_hashes{0};
    auto start_time = std::chrono::steady_clock::now();
    uint64_t extranonce_seed = (uint64_t)std::chrono::steady_clock::now().time_since_epoch().count();

    while (!g_quit) {
        Template t;
        if (!FetchTemplate(rpc, t)) {
            std::printf("Waiting for node/template... (is the seed running?)\n");
            std::fflush(stdout);
            for (int i = 0; i < 10 && !g_quit; ++i)
                std::this_thread::sleep_for(std::chrono::milliseconds(500));
            continue;
        }
        // Seed key for this height's epoch.
        int64_t seed_height = SeedHeightFor(t.height);
        std::vector<unsigned char> seed_key;
        {
            std::string r, hash_hex;
            if (!rpc.Call("getblockhash", "[" + std::to_string(seed_height) + "]", r) ||
                RpcError(r) || !JsonString(r, "result", hash_hex)) {
                std::printf("ERROR: could not get seed block hash at height %lld\n",
                            (long long)seed_height);
                return 1;
            }
            std::vector<unsigned char> disp;
            HexDecode(hash_hex, disp);
            seed_key.assign(disp.rbegin(), disp.rend()); // internal byte order
        }
        if (seed_key != current_seed) {
            std::printf("RandomX fixed genesis seed for height %lld (seed block %lld): "
                        "initialising %s...\n", (long long)t.height, (long long)seed_height,
                        full_mem ? "dataset (takes a minute)" : "cache");
            std::fflush(stdout);
            if (dataset) { randomx_release_dataset(dataset); dataset = nullptr; }
            if (cache) { randomx_release_cache(cache); cache = nullptr; }
            cache = randomx_alloc_cache(base_flags);
            if (!cache && base_flags != RANDOMX_FLAG_DEFAULT) {
                base_flags = RANDOMX_FLAG_DEFAULT;
                cache = randomx_alloc_cache(base_flags);
            }
            if (!cache) { std::printf("ERROR: RandomX cache allocation failed.\n"); return 1; }
            randomx_init_cache(cache, seed_key.data(), seed_key.size());
            if (full_mem) {
                dataset = randomx_alloc_dataset(RANDOMX_FLAG_DEFAULT);
                if (!dataset) {
                    std::printf("WARNING: dataset allocation failed (RAM?) - "
                                "falling back to LIGHT mode.\n");
                    full_mem = false;
                } else {
                    unsigned long items = randomx_dataset_item_count();
                    std::vector<std::thread> initers;
                    int init_threads = threads;
                    for (int i = 0; i < init_threads; ++i) {
                        unsigned long begin = items * (unsigned long)i / (unsigned long)init_threads;
                        unsigned long end = items * (unsigned long)(i + 1) / (unsigned long)init_threads;
                        initers.emplace_back([=]() {
                            randomx_init_dataset(dataset, cache, begin, end - begin);
                        });
                    }
                    for (auto& th : initers) th.join();
                }
            }
            current_seed = seed_key;
            std::printf("RandomX ready.\n");
            std::fflush(stdout);
        }

        // Build coinbase + header.
        std::vector<unsigned char> coinbase_stripped, coinbase_witness;
        BuildCoinbase(t, script_pubkey, extranonce_seed++, coinbase_stripped, coinbase_witness);
        std::vector<unsigned char> merkle = MerkleRoot(t, coinbase_stripped);
        std::vector<unsigned char> prev_disp, target_disp;
        HexDecode(t.prev_hash_hex, prev_disp);
        HexDecode(t.target_hex, target_disp);
        unsigned char header[80] = {0};
        uint32_t version = (uint32_t)t.version;
        std::memcpy(header, &version, 4);
        for (int i = 0; i < 32; ++i) header[4 + i] = prev_disp[31 - i];
        std::memcpy(header + 36, merkle.data(), 32);
        uint32_t ntime = (uint32_t)t.curtime;
        std::memcpy(header + 68, &ntime, 4);
        uint32_t bits = (uint32_t)std::strtoul(t.bits_hex.c_str(), nullptr, 16);
        std::memcpy(header + 72, &bits, 4);
        unsigned char target_le[32];
        for (int i = 0; i < 32; ++i) target_le[i] = target_disp[31 - i];

        double expected = ExpectedHashes(t.target_hex);
        std::printf("Mining height %lld | bits %s | ~%.0f hashes/block expected | "
                    "%d txs in template\n",
                    (long long)t.height, t.bits_hex.c_str(), expected, (int)t.tx_data_hex.size());
        std::fflush(stdout);

        std::atomic<bool> stop{false}, found{false};
        std::atomic<uint32_t> winning_nonce{0};
        std::vector<std::thread> workers;
        randomx_flags vm_flags = base_flags | (full_mem ? RANDOMX_FLAG_FULL_MEM : RANDOMX_FLAG_DEFAULT);
        for (int id = 0; id < threads; ++id) {
            workers.emplace_back([&, id]() {
                randomx_vm* vm = randomx_create_vm(vm_flags, cache, dataset);
                if (!vm && vm_flags != RANDOMX_FLAG_DEFAULT)
                    vm = randomx_create_vm(RANDOMX_FLAG_DEFAULT, cache, dataset);
                if (!vm) { stop = true; return; }
                unsigned char hdr[80];
                std::memcpy(hdr, header, 80);
                uint32_t nonce = (uint32_t)id;
                unsigned char out[RANDOMX_HASH_SIZE];
                uint64_t local = 0;
                while (!stop && !g_quit) {
                    std::memcpy(hdr + 76, &nonce, 4);
                    randomx_calculate_hash(vm, hdr, 80, out);
                    ++local;
                    if (HashMeetsTarget(out, target_le)) {
                        winning_nonce = nonce;
                        found = true;
                        stop = true;
                        break;
                    }
                    nonce += (uint32_t)threads;
                    if (nonce < (uint32_t)threads) break; // wrapped: refresh
                    if ((local & 0x3f) == 0) { total_hashes += local; local = 0; }
                }
                total_hashes += local;
                randomx_destroy_vm(vm);
            });
        }

        auto round_start = std::chrono::steady_clock::now();
        uint64_t last_hashes = total_hashes.load();
        auto last_stat = round_start;
        while (!stop && !g_quit) {
            std::this_thread::sleep_for(std::chrono::milliseconds(500));
            auto now = std::chrono::steady_clock::now();
            if (now - last_stat >= std::chrono::seconds(5)) {
                uint64_t h = total_hashes.load();
                double secs = std::chrono::duration<double>(now - last_stat).count();
                double rate = secs > 0 ? (h - last_hashes) / secs : 0;
                double elapsed = std::chrono::duration<double>(now - start_time).count();
                std::printf("  height %lld | %.1f H/s | %llu hashes | blocks found %lld | "
                            "uptime %dm%02ds\n",
                            (long long)t.height, rate, (unsigned long long)h,
                            (long long)blocks_found, (int)(elapsed / 60), (int)elapsed % 60);
                std::fflush(stdout);
                last_hashes = h; last_stat = now;
                // Tip moved? Compare best-block HASH (not height) so
                // same-height reorganizations also invalidate stale work.
                std::string r;
                if (rpc.Call("getbestblockhash", "[]", r) && !RpcError(r) &&
                    r.find(t.prev_hash_hex) == std::string::npos) {
                    std::printf("  tip hash changed - refreshing template\n");
                    stop = true;
                }
            }
            if (now - round_start >= std::chrono::seconds(60)) stop = true; // refresh txs/time
        }
        stop = true;
        for (auto& w : workers) w.join();
        if (g_quit) break;

        if (found) {
            uint32_t nonce = winning_nonce.load();
            std::memcpy(header + 76, &nonce, 4);
            std::vector<unsigned char> block(header, header + 80);
            AppendVarInt(block, 1 + t.tx_data_hex.size());
            block.insert(block.end(), coinbase_witness.begin(), coinbase_witness.end());
            for (const std::string& txhex : t.tx_data_hex) {
                std::vector<unsigned char> tx;
                HexDecode(txhex, tx);
                block.insert(block.end(), tx.begin(), tx.end());
            }
            std::string block_hex = HexEncode(block.data(), block.size());
            std::string r;
            bool sent = rpc.Call("submitblock", "[\"" + block_hex + "\"]", r);
            bool accepted = sent && !RpcError(r) &&
                (r.find("\"result\": null") != std::string::npos ||
                 r.find("\"result\":null") != std::string::npos);
            if (accepted) {
                ++blocks_found;
                std::printf("*** BLOCK FOUND + ACCEPTED at height %lld "
                            "(nonce %u) - 12.375 KAT to %s, matures in 100 blocks ***\n",
                            (long long)t.height, nonce, address.c_str());
            } else {
                std::printf("Block found but node reply was: %s\n"
                            "(stale tip is normal if another block landed first)\n",
                            sent ? r.c_str() : "no reply");
            }
            std::fflush(stdout);
            if (max_blocks > 0 && blocks_found >= max_blocks) break;
        }
    }

    double elapsed = std::chrono::duration<double>(
        std::chrono::steady_clock::now() - start_time).count();
    std::printf("\nMining stopped. Blocks found this session: %lld | %llu hashes | "
                "avg %.1f H/s | node left running.\n",
                (long long)blocks_found, (unsigned long long)total_hashes.load(),
                elapsed > 0 ? total_hashes.load() / elapsed : 0);
    if (dataset) randomx_release_dataset(dataset);
    if (cache) randomx_release_cache(cache);
    return 0;
}
