export interface ConfigMetadata {
  size: number;
  updatedAt: string;
}

export interface ConfigDownload {
  body: ReadableStream;
  contentType: string;
  meta: ConfigMetadata;
}
