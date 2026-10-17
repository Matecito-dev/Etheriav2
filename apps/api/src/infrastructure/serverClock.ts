export interface ServerClockSnapshot {
  serverTime: string;
  serverLocalTime: string;
  serverTimeZone: string;
  serverUtcOffsetMinutes: number;
}

const pad = (value: number) => String(value).padStart(2, '0');

/** Read wall-clock time and timezone from the machine running the API. */
export function getServerClockSnapshot(now = new Date()): ServerClockSnapshot {
  const serverTimeZone = Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC';
  const serverLocalTime = [
    `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`,
    `${pad(now.getHours())}:${pad(now.getMinutes())}:${pad(now.getSeconds())}`,
  ].join('T');

  return {
    serverTime: now.toISOString(),
    serverLocalTime,
    serverTimeZone,
    serverUtcOffsetMinutes: -now.getTimezoneOffset(),
  };
}

export function getServerClockHeaders(snapshot = getServerClockSnapshot()) {
  return {
    'X-Etheria-Server-Time': snapshot.serverTime,
    'X-Etheria-Server-Local-Time': snapshot.serverLocalTime,
    'X-Etheria-Server-Timezone': snapshot.serverTimeZone,
    'X-Etheria-Server-UTC-Offset-Minutes': String(snapshot.serverUtcOffsetMinutes),
  };
}
