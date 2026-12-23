//! Device-only QA sidecar for a Mac's existing developer tunnel. No media is recorded or decoded.
use idevice::{
    RsdService,
    core_device::{
        CallInfoBlob, DisplayServiceClient, build_screen_audio_offer, build_screen_video_offer,
        build_start_audio_parameters, build_start_video_parameters,
    },
};
use std::{
    io::{self, BufRead, Write},
    net::SocketAddrV6,
    time::Duration,
};
use tokio::{net::TcpStream, time::timeout};
use uuid::Uuid;

fn failure(error: &idevice::IdeviceError) {
    // The pinned client wraps the error dictionary in a string. Return only its numeric code.
    if let idevice::IdeviceError::CoreDevice(idevice::core_device::CoreDeviceError::DeviceError(
        detail,
    )) = error
    {
        if let Some((_, tail)) = detail.split_once(r#""code""#) {
            let code: String = tail
                .chars()
                .take(32)
                .take_while(|c| *c != ',')
                .filter(char::is_ascii_digit)
                .collect();
            if let Ok(value) = code.parse::<u32>() {
                eprintln!("code={value}");
            }
        }
    }
}

async fn start(line: &str) -> Result<(), &'static str> {
    let mut items = line.split_whitespace();
    let target = items
        .next()
        .and_then(|s| s.parse::<SocketAddrV6>().ok())
        .ok_or("address")?;
    let port = items
        .next()
        .and_then(|s| s.parse::<u16>().ok())
        .ok_or("port")?;
    let audio_port = items
        .next()
        .and_then(|s| s.parse::<u16>().ok())
        .ok_or("audio port")?;
    let session = items
        .next()
        .and_then(|s| Uuid::parse_str(s).ok())
        .ok_or("session")?;
    let id = items
        .next()
        .and_then(|s| s.parse::<u32>().ok())
        .ok_or("id")?;
    if target.ip().segments()[0] & 0xfe00 != 0xfc00
        || id == 0
        || port == 0
        || audio_port == 0
        || audio_port == port
    {
        return Err("not a QA tunnel");
    }
    let socket = TcpStream::connect(target).await.map_err(|_| "connect")?;
    let local = socket.local_addr().map_err(|_| "local")?.ip();
    let mut client = DisplayServiceClient::from_stream(Box::new(socket))
        .await
        .map_err(|_| "service")?;
    let support = client
        .get_media_support_info()
        .await
        .map_err(|_| "support query")?;
    let features = support
        .as_dictionary()
        .and_then(|d| d.get("supportedFeatures"))
        .and_then(|v| v.as_unsigned_integer())
        .ok_or("missing feature mask")?;
    if features == 0 {
        return Err("no display features");
    }
    let status = client
        .get_media_stream_server_status()
        .await
        .map_err(|_| "status")?;
    if !status
        .as_dictionary()
        .and_then(|s| s.get("sessions"))
        .and_then(|v| v.as_array())
        .is_some_and(Vec::is_empty)
    {
        return Err("display busy");
    }
    let info = CallInfoBlob {
        client_version: 1,
        device_type: items.next().ok_or("model")?.to_owned(),
        os_version: items.next().ok_or("os")?.to_owned(),
        framework_version: items.next().ok_or("av")?.to_owned(),
        ..Default::default()
    };
    // Device Hub negotiates its system-audio channel before video, with the same session ID.
    // The parent only reserves that port; it never reads any audio samples.
    let audio = build_screen_audio_offer(&Uuid::new_v4().to_string().to_uppercase(), &info)
        .map_err(|_| "audio offer")?;
    let audio_params = build_start_audio_parameters(
        &local.to_string(),
        audio_port,
        &target.ip().to_string(),
        50000,
        audio,
        140,
        session,
    );
    client.start_media_stream(audio_params).await.map_err(|e| {
        failure(&e);
        "audio setup"
    })?;
    let offer = build_screen_video_offer(&Uuid::new_v4().to_string().to_uppercase(), &info, id)
        .map_err(|_| "offer")?;
    let params = build_start_video_parameters(
        &local.to_string(),
        port,
        &target.ip().to_string(),
        50001,
        offer,
        140,
        1,
        session,
    );
    let reply = client.start_media_stream(params).await.map_err(|e| {
        failure(&e);
        "stream"
    })?;
    let actual = reply
        .as_dictionary()
        .and_then(|d| d.get("connection"))
        .and_then(|v| v.as_dictionary())
        .and_then(|d| d.get("streamConfig"))
        .and_then(|v| v.as_dictionary())
        .and_then(|d| d.get("RemoteSSRC"))
        .and_then(|v| v.as_unsigned_integer());
    if actual != Some(id.into()) {
        return Err("identity");
    }
    println!("ready");
    io::stdout().flush().map_err(|_| "stdout")?;
    // The parent checks ownership via the status API, then selectively stops the stream.
    io::stdin()
        .read_line(&mut String::new())
        .map_err(|_| "stdin")?;
    drop(client);
    Ok(())
}

#[tokio::main(flavor = "current_thread")]
async fn main() {
    let Some(Ok(config)) = io::stdin().lock().lines().next() else {
        return;
    };
    match timeout(Duration::from_secs(15), start(&config)).await {
        Ok(Ok(())) => (),
        Ok(Err(phase)) => println!("failed {phase}"),
        Err(_) => println!("timeout"),
    }
}
