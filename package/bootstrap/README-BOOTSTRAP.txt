KAT BOOTSTRAP SNAPSHOT - canonical chain import (v44)
=====================================================
For a PC that cannot reach the seed P2P (STALE/FORK, peers stuck,
Connect Seed Now says TCP/handshake failed). Importing a snapshot
does not need P2P. Testnet only, coins have NO value.

USER (DeWayn): one click
  Settings > Import Bootstrap... > pick kat-bootstrap-<height>.zip
  The app verifies manifest + genesis + SHA256 of EVERY file before
  anything moves, copies wallets to backups\bootstrap-<date>,
  renames old blocks/chainstate/indexes to .pre-bootstrap-<date>
  (never deletes blocks or keys), imports, starts the node, and
  verifies height + best hash. Mismatch = automatic rollback.
  Then press START. Miner stays held until the tip is fresh.

SNAPSHOT FORMAT kat-bootstrap-v1 (zip)
  manifest.json
    { "format":"kat-bootstrap-v1", "chain":"test",
      "genesisHash":"0012c65fc8f3f96b0421df4cd5f94a64efa36ca746b473c465ec6bf1575bccbe",
      "height":<int>, "bestHash":"<hash at height>",
      "createdUtc":"...", "source":"aws-anchor",
      "files":[{"path":"testnet3/blocks/blk00000.dat",
                "sha256":"...","bytes":123}, ...] }
  testnet3/blocks/...      (blk*.dat, rev*.dat, index/)
  testnet3/chainstate/...  (CURRENT, MANIFEST-*, *.ldb)
  NO wallets, NO keys, NO banlist/peers.dat in a snapshot. Ever.

ANCHOR / SideKick: make a snapshot (2 minutes)
  1. kat-cli -chain=test getblockchaininfo   -> note blocks + bestblockhash
     kat-cli -chain=test getblockhash 0      -> genesis (must match above)
  2. kat-cli -chain=test stop                -> wait for katd to exit
     (chainstate must be closed or the copy can be inconsistent)
  3. powershell -ExecutionPolicy Bypass -File advanced\MAKE-BOOTSTRAP-SNAPSHOT.ps1 `
       -Datadir <anchor datadir> -Height <blocks> -BestHash <bestblockhash> `
       -GenesisHash <genesis> -OutZip kat-bootstrap-<blocks>.zip
  4. Restart the anchor node. Send DeWayn the zip + its SHA256.
  Linux anchor: same layout by hand - stop node, copy testnet3/blocks
  + testnet3/chainstate, write manifest.json with sha256sum of every
  file, zip. The importer only cares about the format above.

TRUST NOTE: a snapshot is only as honest as its maker. The importer
proves integrity (SHA256/genesis/height/best-hash vs the public
gateway fork check after import), not that the maker was honest.
Only import snapshots from the anchor/DeWayn. After import the node
still syncs from the seed and re-validates new blocks normally.
