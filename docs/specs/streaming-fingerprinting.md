# Streaming fingerprint

The identity of an archive: its SHA-256 digest and its exact byte size. The store, the journal, the upload
and the duplicate check use it.

- The agent reads the file in chunks (1 MiB) and updates the hash with each one. It never holds the whole file
  in memory.
- The result is the digest in lowercase hexadecimal and the number of bytes that were hashed. The number is
  the file size at the start, so bytes that are appended later do not count.
- An empty file has size 0 and the digest
  `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`. The bytes `abc` have size 3 and the
  digest `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad`.
- When the file vanishes, shrinks, or becomes unreadable during the read, the fingerprint fails with an error
  and gives no digest.
- The agent never changes the bytes, the name or the timestamps of the source.
