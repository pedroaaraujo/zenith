{ Camada de compatibilidade (DEPRECATED). Use Zenith.Constants.
  Constantes sem equivalente em Zenith.Constants e, portanto, sem 'deprecated':
  ApplicationYaml, ImagePng, ImageJpeg, ImageGif, VideoMp4, AudioMpeg, ApplicationJavascript, ApplicationFontWoff, ApplicationFontWoff2, ApplicationEot, ApplicationOpentype, ApplicationTrueType, ImageSvgXml, ImageWebp, AudioOgg, VideoOgg, VideoWebm, TextCss, ApplicationZip, ApplicationRar, ApplicationGzip, ApplicationTar, ApplicationJsonLd, ApplicationGraphql, TextMarkdown, ApplicationXhtmlXml, ApplicationSoapXml, ApplicationVndMsExcel, ApplicationVndMsWord, ApplicationVndOpenxmlformatsOfficedocumentSpreadsheetmlSheet, ApplicationVndOpenxmlformatsOfficedocumentWordprocessingmlDocument }
unit Zenith.Consts;

{$mode ObjFPC}{$H+}

interface

const
  {$REGION CONTENTTYPE}
  ApplicationJson                   = 'application/json; charset=utf-8' deprecated 'Use MIME_APPLICATION_JSON_UTF8 de Zenith.Constants';
  ApplicationProblemJson            = 'application/problem+json; charset=utf-8' deprecated 'Use MIME_APPLICATION_PROBLEM_JSON_UTF8 de Zenith.Constants';
  ApplicationXml                    = 'application/xml' deprecated 'Use MIME_APPLICATION_XML de Zenith.Constants';
  ApplicationYaml                   = 'application/x-yaml';
  TextPlain                         = 'text/plain' deprecated 'Use MIME_TEXT_PLAIN de Zenith.Constants';
  TextHtml                          = 'text/html' deprecated 'Use MIME_TEXT_HTML de Zenith.Constants';
  TextCsv                           = 'text/csv' deprecated 'Use MIME_TEXT_CSV de Zenith.Constants';
  ApplicationPdf                    = 'application/pdf' deprecated 'Use MIME_APPLICATION_PDF de Zenith.Constants';
  ApplicationOctetStream            = 'application/octet-stream' deprecated 'Use MIME_APPLICATION_OCTET_STREAM de Zenith.Constants';
  ImagePng                          = 'image/png';
  ImageJpeg                         = 'image/jpeg';
  ImageGif                          = 'image/gif';
  VideoMp4                          = 'video/mp4';
  AudioMpeg                         = 'audio/mpeg';
  MultipartFormData                 = 'multipart/form-data' deprecated 'Use MIME_MULTIPART_FORM_DATA de Zenith.Constants';
  ApplicationJavascript             = 'application/javascript';
  ApplicationFontWoff               = 'application/font-woff';
  ApplicationFontWoff2              = 'application/font-woff2';
  ApplicationEot                    = 'application/vnd.ms-fontobject';
  ApplicationOpentype               = 'application/font-otf';
  ApplicationTrueType               = 'application/font-ttf';
  ImageSvgXml                       = 'image/svg+xml';
  ImageWebp                         = 'image/webp';
  AudioOgg                          = 'audio/ogg';
  VideoOgg                          = 'video/ogg';
  VideoWebm                         = 'video/webm';
  TextCss                           = 'text/css';
  ApplicationZip                    = 'application/zip';
  ApplicationRar                    = 'application/x-rar-compressed';
  ApplicationGzip                   = 'application/gzip';
  ApplicationTar                    = 'application/x-tar';
  ApplicationJsonLd                 = 'application/ld+json';
  ApplicationGraphql                = 'application/graphql';
  TextXml                           = 'text/xml' deprecated 'Use MIME_TEXT_XML de Zenith.Constants';
  TextMarkdown                      = 'text/markdown';
  ApplicationXhtmlXml               = 'application/xhtml+xml';
  ApplicationJsonPatchJson          = 'application/json-patch+json' deprecated 'Use MIME_APPLICATION_JSON_PATCH de Zenith.Constants';
  ApplicationSoapXml                = 'application/soap+xml';
  ApplicationVndMsExcel             = 'application/vnd.ms-excel';
  ApplicationVndMsWord              = 'application/vnd.ms-word';
  ApplicationVndOpenxmlformatsOfficedocumentSpreadsheetmlSheet = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';  
  ApplicationVndOpenxmlformatsOfficedocumentWordprocessingmlDocument = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
  {$ENDREGION}

  {$REGION STATUS}
  // 1xx - Informational
  StatusContinue                            = 100 deprecated 'Use HTTP_STATUS_CONTINUE de Zenith.Constants';         //[RFC7231, Section 6.2.1]
  StatusSwitchingProtocols                  = 101 deprecated 'Use HTTP_STATUS_SWITCHING_PROTOCOLS de Zenith.Constants';         //[RFC7231, Section 6.2.2]
  StatusProcessing                          = 102 deprecated 'Use HTTP_STATUS_PROCESSING de Zenith.Constants';         //[RFC2518]
  StatusEarlyHints                          = 103 deprecated 'Use HTTP_STATUS_EARLY_HINTS de Zenith.Constants';         //[RFC8297]

  // 2xx - Success
  StatusOK                                  = 200 deprecated 'Use HTTP_STATUS_OK de Zenith.Constants';         //[RFC7231, Section 6.3.1]
  StatusCreated                             = 201 deprecated 'Use HTTP_STATUS_CREATED de Zenith.Constants';         //[RFC7231, Section 6.3.2]
  StatusAccepted                            = 202 deprecated 'Use HTTP_STATUS_ACCEPTED de Zenith.Constants';         //[RFC7231, Section 6.3.3]
  StatusNonAuthoritativeInformation         = 203 deprecated 'Use HTTP_STATUS_NON_AUTHORITATIVE_INFORMATION de Zenith.Constants';         //[RFC7231, Section 6.3.4]
  StatusNoContent                           = 204 deprecated 'Use HTTP_STATUS_NO_CONTENT de Zenith.Constants';         //[RFC7231, Section 6.3.5]
  StatusResetContent                        = 205 deprecated 'Use HTTP_STATUS_RESET_CONTENT de Zenith.Constants';         //[RFC7231, Section 6.3.6]
  StatusPartialContent                      = 206 deprecated 'Use HTTP_STATUS_PARTIAL_CONTENT de Zenith.Constants';         //[RFC7233, Section 4.1]
  StatusMultiStatus                         = 207 deprecated 'Use HTTP_STATUS_MULTI_STATUS de Zenith.Constants';         //[RFC4918]
  StatusAlreadyReported                     = 208 deprecated 'Use HTTP_STATUS_ALREADY_REPORTED de Zenith.Constants';         //[RFC5842]
  StatusIMUsed                              = 226 deprecated 'Use HTTP_STATUS_IM_USED de Zenith.Constants';         //[RFC3229]

  // 3xx - Redirection
  StatusMultipleChoices                     = 300 deprecated 'Use HTTP_STATUS_MULTIPLE_CHOICES de Zenith.Constants';         //[RFC7231, Section 6.4.1]
  StatusMovedPermanently                    = 301 deprecated 'Use HTTP_STATUS_MOVED_PERMANENTLY de Zenith.Constants';         //[RFC7231, Section 6.4.2]
  StatusFound                               = 302 deprecated 'Use HTTP_STATUS_FOUND de Zenith.Constants';         //[RFC7231, Section 6.4.3]
  StatusSeeOther                            = 303 deprecated 'Use HTTP_STATUS_SEE_OTHER de Zenith.Constants';         //[RFC7231, Section 6.4.4]
  StatusNotModified                         = 304 deprecated 'Use HTTP_STATUS_NOT_MODIFIED de Zenith.Constants';         //[RFC7232, Section 4.1]
  StatusUseProxy                            = 305 deprecated 'Use HTTP_STATUS_USE_PROXY de Zenith.Constants';         //[RFC7231, Section 6.4.5]
  StatusTemporaryRedirect                   = 307 deprecated 'Use HTTP_STATUS_TEMPORARY_REDIRECT de Zenith.Constants';         //[RFC7231, Section 6.4.7]
  StatusPermanentRedirect                   = 308 deprecated 'Use HTTP_STATUS_PERMANENT_REDIRECT de Zenith.Constants';         //[RFC7538]

  // 4xx - Client Errors
  StatusBadRequest                          = 400 deprecated 'Use HTTP_STATUS_BAD_REQUEST de Zenith.Constants';         //[RFC7231, Section 6.5.1]
  StatusUnauthorized                        = 401 deprecated 'Use HTTP_STATUS_UNAUTHORIZED de Zenith.Constants';         //[RFC7235, Section 3.1]
  StatusPaymentRequired                     = 402 deprecated 'Use HTTP_STATUS_PAYMENT_REQUIRED de Zenith.Constants';         //[RFC7231, Section 6.5.2]
  StatusForbidden                           = 403 deprecated 'Use HTTP_STATUS_FORBIDDEN de Zenith.Constants';         //[RFC7231, Section 6.5.3]
  StatusNotFound                            = 404 deprecated 'Use HTTP_STATUS_NOT_FOUND de Zenith.Constants';         //[RFC7231, Section 6.5.4]
  StatusMethodNotAllowed                    = 405 deprecated 'Use HTTP_STATUS_METHOD_NOT_ALLOWED de Zenith.Constants';         //[RFC7231, Section 6.5.5]
  StatusNotAcceptable                       = 406 deprecated 'Use HTTP_STATUS_NOT_ACCEPTABLE de Zenith.Constants';         //[RFC7231, Section 6.5.6]
  StatusProxyAuthenticationRequired         = 407 deprecated 'Use HTTP_STATUS_PROXY_AUTHENTICATION_REQUIRED de Zenith.Constants';         //[RFC7235, Section 3.2]
  StatusRequestTimeout                      = 408 deprecated 'Use HTTP_STATUS_REQUEST_TIMEOUT de Zenith.Constants';         //[RFC7231, Section 6.5.7]
  StatusConflict                            = 409 deprecated 'Use HTTP_STATUS_CONFLICT de Zenith.Constants';         //[RFC7231, Section 6.5.8]
  StatusGone                                = 410 deprecated 'Use HTTP_STATUS_GONE de Zenith.Constants';         //[RFC7231, Section 6.5.9]
  StatusLengthRequired                      = 411 deprecated 'Use HTTP_STATUS_LENGTH_REQUIRED de Zenith.Constants';         //[RFC7231, Section 6.5.10]
  StatusPreconditionFailed                  = 412 deprecated 'Use HTTP_STATUS_PRECONDITION_FAILED de Zenith.Constants';         //[RFC7232, Section 4.2]
  StatusPayloadTooLarge                     = 413 deprecated 'Use HTTP_STATUS_PAYLOAD_TOO_LARGE de Zenith.Constants';         //[RFC7231, Section 6.5.11]
  StatusURITooLong                          = 414 deprecated 'Use HTTP_STATUS_URI_TOO_LONG de Zenith.Constants';         //[RFC7231, Section 6.5.12]
  StatusUnsupportedMediaType                = 415 deprecated 'Use HTTP_STATUS_UNSUPPORTED_MEDIA_TYPE de Zenith.Constants';         //[RFC7231, Section 6.5.13]
  StatusRangeNotSatisfiable                 = 416 deprecated 'Use HTTP_STATUS_RANGE_NOT_SATISFIABLE de Zenith.Constants';         //[RFC7233, Section 4.4]
  StatusExpectationFailed                   = 417 deprecated 'Use HTTP_STATUS_EXPECTATION_FAILED de Zenith.Constants';         //[RFC7231, Section 6.5.14]
  StatusUnprocessableEntity                 = 422 deprecated 'Use HTTP_STATUS_UNPROCESSABLE_ENTITY de Zenith.Constants';         //[RFC4918, Section 11.2]
  StatusTooManyRequests                     = 429 deprecated 'Use HTTP_STATUS_TOO_MANY_REQUESTS de Zenith.Constants';

  // 5xx - Server Errors
  StatusInternalServerError                 = 500 deprecated 'Use HTTP_STATUS_INTERNAL_SERVER_ERROR de Zenith.Constants';         //[RFC7231, Section 6.6.1]
  StatusNotImplemented                      = 501 deprecated 'Use HTTP_STATUS_NOT_IMPLEMENTED de Zenith.Constants';         //[RFC7231, Section 6.6.2]
  StatusBadGateway                          = 502 deprecated 'Use HTTP_STATUS_BAD_GATEWAY de Zenith.Constants';         //[RFC7231, Section 6.6.3]
  StatusServiceUnavailable                  = 503 deprecated 'Use HTTP_STATUS_SERVICE_UNAVAILABLE de Zenith.Constants';         //[RFC7231, Section 6.6.4]
  StatusGatewayTimeout                      = 504 deprecated 'Use HTTP_STATUS_GATEWAY_TIMEOUT de Zenith.Constants';         //[RFC7231, Section 6.6.5]
  StatusHTTPVersionNotSupported             = 505 deprecated 'Use HTTP_STATUS_HTTP_VERSION_NOT_SUPPORTED de Zenith.Constants';         //[RFC7231, Section 6.6.6]
  StatusInsufficientStorage                 = 507 deprecated 'Use HTTP_STATUS_INSUFFICIENT_STORAGE de Zenith.Constants';         //[RFC4918]
  StatusLoopDetected                        = 508 deprecated 'Use HTTP_STATUS_LOOP_DETECTED de Zenith.Constants';         //[RFC5842]
  StatusNotExtended                         = 510 deprecated 'Use HTTP_STATUS_NOT_EXTENDED de Zenith.Constants';         //[RFC2774]
  StatusNetworkAuthenticationRequired       = 511 deprecated 'Use HTTP_STATUS_NETWORK_AUTHENTICATION_REQUIRED de Zenith.Constants';         //[RFC6585]
  {$ENDREGION}

implementation

end.
