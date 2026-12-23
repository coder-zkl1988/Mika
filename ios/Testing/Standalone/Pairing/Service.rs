//! Temporary iPhone diagnostic. A greeting to one local default service only. No credential,
//! no pair setup, no validation attempts, no port enumeration, and no external IP addresses.
use idevice::IdeviceError;
use idevice::remote_pairing::{RemotePairingClient, RpPairingSocket};
use std::{
    io::ErrorKind,
    net::{IpAddr, Ipv4Addr, Ipv6Addr},
    time::Duration,
};
use tokio::{
    net::{TcpSocket, TcpStream},
    time::timeout,
};

#[unsafe(no_mangle)]
pub extern "C" fn mika_local_rp_greeting(ipv6: bool, own_v4: u32) -> i32 {
    std::panic::catch_unwind(|| {
        let Ok(runtime) = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
        else {
            return 4;
        };
        runtime.block_on(async {
            let local = if ipv6 {
                IpAddr::V6(Ipv6Addr::LOCALHOST)
            } else {
                IpAddr::V4(Ipv4Addr::LOCALHOST)
            };
            let stream = if own_v4 != 0 {
                // Only bind to an address currently assigned to this iPhone. Both ends must be local.
                let device = Ipv4Addr::from(own_v4);
                if !device.is_private() {
                    return 12;
                }
                let Ok(socket) = TcpSocket::new_v4() else {
                    return 12;
                };
                if socket.bind((device, 0).into()).is_err() {
                    return 12;
                }
                let Ok(Ok(stream)) = timeout(
                    Duration::from_secs(3),
                    socket.connect((device, 49152).into()),
                )
                .await
                else {
                    return 1;
                };
                if stream.local_addr().ok().map(|x| x.ip()) != Some(IpAddr::V4(device))
                    || stream.peer_addr().ok().map(|x| x.ip()) != Some(IpAddr::V4(device))
                {
                    return 12;
                }
                stream
            } else {
                let Ok(Ok(stream)) =
                    timeout(Duration::from_secs(3), TcpStream::connect((local, 49152))).await
                else {
                    return 1;
                };
                stream
            };
            let mut client = RemotePairingClient::new(RpPairingSocket::new(stream), "Mika QA");
            match timeout(Duration::from_secs(6), client.attempt_pair_verify()).await {
                Ok(Ok(_)) => 0,
                Ok(Err(IdeviceError::Socket(e))) => match e.kind() {
                    ErrorKind::UnexpectedEof => 5,
                    ErrorKind::ConnectionReset => 6,
                    ErrorKind::BrokenPipe => 7,
                    ErrorKind::PermissionDenied => 8,
                    _ => 9,
                },
                Ok(Err(IdeviceError::UnexpectedResponse(_))) => 10,
                Ok(Err(IdeviceError::Json(_))) => 11,
                Ok(Err(_)) => 2,
                Err(_) => 3,
            }
        })
    })
    .unwrap_or(4)
}
