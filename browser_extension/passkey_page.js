/**
 * PASSNEST — passkeys, the part that runs as a script of the page.
 *
 * Offers each passkey request to PASSNEST first. When PASSNEST isn't there,
 * has no fitting passkey or the person prefers it, the browser handles the
 * request as usual. Nothing here is trusted: PASSNEST checks the website with
 * the address from the browser, and asks the person in its own window.
 */
(function () {
  const container = navigator.credentials;
  if (!container || !window.PublicKeyCredential || !window.isSecureContext) return;

  const nativeCreate = container.create.bind(container);
  const nativeGet = container.get.bind(container);

  function toText(source) {
    const bytes = ArrayBuffer.isView(source)
      ? new Uint8Array(source.buffer, source.byteOffset, source.byteLength)
      : new Uint8Array(source);
    let text = '';
    for (const byte of bytes) text += String.fromCharCode(byte);
    return btoa(text).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }

  function toBuffer(text) {
    const raw = atob(text.replace(/-/g, '+').replace(/_/g, '/'));
    return Uint8Array.from(raw, (c) => c.charCodeAt(0)).buffer;
  }

  const describe = (list) =>
    Array.from(list || [], (item) => ({ type: item.type, id: toText(item.id) }));

  function ask(kind, options, signal) {
    return new Promise((resolve, reject) => {
      const id = crypto.randomUUID();
      function done() {
        window.removeEventListener('message', onMessage);
        if (signal) signal.removeEventListener('abort', onAbort);
      }
      function onMessage(event) {
        const data = event.data;
        if (event.source !== window || !data || data.passnest !== 'answer' || data.id !== id) return;
        done();
        resolve(data.response || { ok: false });
      }
      function onAbort() {
        done();
        window.postMessage({ passnest: 'cancel', id }, window.location.origin);
        reject(signal.reason);
      }
      window.addEventListener('message', onMessage);
      if (signal) signal.addEventListener('abort', onAbort);
      window.postMessage({ passnest: 'ask', id, kind, options }, window.location.origin);
    });
  }

  function dress(prototype, values) {
    const object = Object.create(prototype);
    for (const [name, value] of Object.entries(values)) {
      Object.defineProperty(object, name, { value, enumerable: true });
    }
    return object;
  }

  function toCredential(answer, isNew, extensions) {
    const response = isNew
      ? dress(AuthenticatorAttestationResponse.prototype, {
          clientDataJSON: toBuffer(answer.clientDataJSON),
          attestationObject: toBuffer(answer.attestationObject),
          getAuthenticatorData: () => toBuffer(answer.authenticatorData),
          getPublicKey: () => toBuffer(answer.publicKey),
          getPublicKeyAlgorithm: () => answer.algorithm,
          getTransports: () => ['hybrid', 'internal'],
        })
      : dress(AuthenticatorAssertionResponse.prototype, {
          clientDataJSON: toBuffer(answer.clientDataJSON),
          authenticatorData: toBuffer(answer.authenticatorData),
          signature: toBuffer(answer.signature),
          userHandle: answer.userHandle ? toBuffer(answer.userHandle) : null,
        });
    const results = isNew && extensions && extensions.credProps ? { credProps: { rk: true } } : {};
    const json = isNew
      ? {
          clientDataJSON: answer.clientDataJSON,
          attestationObject: answer.attestationObject,
          authenticatorData: answer.authenticatorData,
          publicKey: answer.publicKey,
          publicKeyAlgorithm: answer.algorithm,
          transports: ['hybrid', 'internal'],
        }
      : {
          clientDataJSON: answer.clientDataJSON,
          authenticatorData: answer.authenticatorData,
          signature: answer.signature,
          userHandle: answer.userHandle || undefined,
        };
    return dress(PublicKeyCredential.prototype, {
      id: answer.id,
      rawId: toBuffer(answer.id),
      type: 'public-key',
      authenticatorAttachment: 'platform',
      response,
      getClientExtensionResults: () => results,
      toJSON: () => ({
        id: answer.id,
        rawId: answer.id,
        type: 'public-key',
        authenticatorAttachment: 'platform',
        clientExtensionResults: results,
        response: json,
      }),
    });
  }

  async function handle(isNew, options, request, native) {
    if (options.signal && options.signal.aborted) throw options.signal.reason;
    const answer = await ask(isNew ? 'create' : 'get', request, options.signal);
    if (answer.ok && answer.credential) {
      return toCredential(answer.credential, isNew, options.publicKey.extensions);
    }
    if (answer.status === 'declined') {
      throw new DOMException('The request was declined.', 'NotAllowedError');
    }
    if (answer.status === 'exists') {
      throw new DOMException('There is a passkey for this account already.', 'InvalidStateError');
    }
    return native(options);
  }

  container.create = async function create(options) {
    const wanted = options && options.publicKey;
    const selection = (wanted && wanted.authenticatorSelection) || {};
    if (!wanted || options.mediation === 'conditional' ||
        selection.authenticatorAttachment === 'cross-platform') {
      return nativeCreate(options);
    }
    let request;
    try {
      request = {
        challenge: toText(wanted.challenge),
        rp: { id: wanted.rp.id, name: String(wanted.rp.name || '') },
        user: {
          id: toText(wanted.user.id),
          name: String(wanted.user.name || ''),
          displayName: String(wanted.user.displayName || ''),
        },
        pubKeyCredParams: Array.from(wanted.pubKeyCredParams || [], (p) => ({ type: p.type, alg: p.alg })),
        excludeCredentials: describe(wanted.excludeCredentials),
        authenticatorSelection: { userVerification: selection.userVerification },
      };
    } catch (_) {
      return nativeCreate(options); // the browser explains what is wrong
    }
    return handle(true, options, request, nativeCreate);
  };

  container.get = async function get(options) {
    const wanted = options && options.publicKey;
    if (!wanted || options.mediation === 'conditional' || options.mediation === 'silent') {
      return nativeGet(options);
    }
    let request;
    try {
      request = {
        challenge: toText(wanted.challenge),
        rpId: wanted.rpId,
        allowCredentials: describe(wanted.allowCredentials),
        userVerification: wanted.userVerification,
      };
    } catch (_) {
      return nativeGet(options);
    }
    return handle(false, options, request, nativeGet);
  };
})();
