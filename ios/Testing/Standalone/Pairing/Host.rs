//! USB research client. The only network address comes from the selected phone's existing RSD.
//! No provisioning via LAN, no PIN entry on the host, no raw logs, and no unencrypted file output.
use idevice::{
    RemoteXpcClient,
    remote_pairing::{RemotePairingClient, RpPairingFile},
};
use std::{net::SocketAddrV6, time::Duration};
use tokio::{net::TcpStream, time::timeout};
use uuid::Uuid;
use zeroize::Zeroizing;

type Client = RemotePairingClient<RemoteXpcClient<TcpStream>>;
type Sink = extern "C" fn(*const u8, usize) -> bool;

async fn open(address: SocketAddrV6, host: &str) -> Result<Client, i32> {
    let tcp = TcpStream::connect(address).await.map_err(|_| 11)?;
    let mut conn = RemoteXpcClient::new(tcp).await.map_err(|_| 12)?;
    conn.do_handshake().await.map_err(|_| 13)?;
    conn.recv_root().await.map_err(|_| 14)?;
    Ok(RemotePairingClient::new(conn, host))
}

async fn perform(target: SocketAddrV6, create: bool, sink: Sink) -> Result<(), i32> {
    let name = format!("Mika QA {}", &Uuid::new_v4().simple().to_string()[..8]);
    let mut client = timeout(Duration::from_secs(12), open(target, &name))
        .await
        .map_err(|_| 15)??;
    if !create {
        timeout(Duration::from_secs(8), client.attempt_pair_verify())
            .await
            .map_err(|_| 16)?
            .map_err(|_| 17)?;
        return Ok(());
    }
    let mut record = RpPairingFile::generate(&name);
    // On a paired iPhone the library uses the iOS consent flow. A different device requiring
    // a PIN callback is out of scope. No PIN is guessed, collected, or substituted.
    let approval = client.connect(&mut record, std::future::pending::<String>);
    timeout(Duration::from_secs(150), approval)
        .await
        .map_err(|_| 20)?
        .map_err(|_| 21)?;
    client.paired_peer_device().map_err(|_| 22)?;
    drop(client);
    let bytes = Zeroizing::new(record.to_bytes());
    drop(record);
    if bytes.is_empty() || bytes.len() > 65536 {
        return Err(23);
    }
    let mut check = RpPairingFile::from_bytes(&bytes).map_err(|_| 24)?;
    // The fresh connection may verify only. It may never initiate a second pairing.
    let verified = timeout(Duration::from_secs(18), async {
        let mut second = open(target, &name).await?;
        second.attempt_pair_verify().await.map_err(|_| 25)?;
        second.validate_pairing(&mut check).await.map_err(|_| 26)
    })
    .await;
    drop(check);
    // Retain the new record only in the requesting phone's sealed envelope, even if the
    // secondary USB check was unavailable. The phone must still perform its own verification.
    if !sink(bytes.as_ptr(), bytes.len()) {
        return Err(27);
    }
    match verified {
        Ok(Ok(())) => Ok(()),
        _ => Err(28),
    }
}

/// # Safety
/// The host supplies an ASCII socket address and a synchronous encryption callback. Its
/// borrowed input must not escape the call or be written to stdout, diagnostics, or disk.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mika_usb_pair(
    address: *const u8,
    count: usize,
    create: bool,
    sink: Sink,
) -> i32 {
    std::panic::catch_unwind(|| {
        if address.is_null() || !(3..=96).contains(&count) {
            return 1;
        }
        let input = unsafe { std::slice::from_raw_parts(address, count) };
        let Some(target) = std::str::from_utf8(input)
            .ok()
            .and_then(|s| s.parse::<SocketAddrV6>().ok())
        else {
            return 2;
        };
        if target.ip().segments()[0] & 0xfe00 != 0xfc00 || target.port() == 0 {
            return 3;
        }
        let Ok(runtime) = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
        else {
            return 4;
        };
        runtime
            .block_on(perform(target, create, sink))
            .err()
            .unwrap_or(0)
    })
    .unwrap_or(5)
}
