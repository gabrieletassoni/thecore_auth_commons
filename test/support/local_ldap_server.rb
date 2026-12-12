# frozen_string_literal: true

require 'openssl'
require 'socket'

# A local LDAP server that answers every bind with success, in clear or over TLS with a certificate
# from a CA made here, so the LDAP transports (AUTH-078) run against a real TLS handshake.
# rubocop:disable-next Metrics/AbcSize, Metrics/MethodLength -- a test PKI: one readable recipe per certificate
class LocalLdapServer
  attr_reader :port, :ca_pem

  # A CA and a certificate it signs for `names` (DNS names or IP addresses).
  def self.pki(names)
    ca_key = OpenSSL::PKey::RSA.new(2048)
    ca = certificate('/CN=Test CA', ca_key, ca_key, nil) do |cert, ext|
      cert.add_extension(ext.create_extension('basicConstraints', 'CA:TRUE', true))
      cert.add_extension(ext.create_extension('keyUsage', 'keyCertSign, cRLSign', true))
    end
    key = OpenSSL::PKey::RSA.new(2048)
    leaf = certificate("/CN=#{names.first}", key, ca_key, ca) do |cert, ext|
      alt = names.map { |n| n.match?(/\A[\d.]+\z/) ? "IP:#{n}" : "DNS:#{n}" }.join(',')
      cert.add_extension(ext.create_extension('subjectAltName', alt))
    end
    { ca: ca, cert: leaf, key: key }
  end

  def self.certificate(subject, key, signer_key, issuer)
    OpenSSL::X509::Certificate.new.tap do |cert|
      cert.version = 2
      cert.serial = SecureRandom.random_number(2**64)
      cert.subject = OpenSSL::X509::Name.parse(subject)
      cert.issuer = issuer ? issuer.subject : cert.subject
      cert.public_key = key.public_key
      cert.not_before = Time.now.utc - 60
      cert.not_after = Time.now.utc + 3600
      ext = OpenSSL::X509::ExtensionFactory.new(issuer || cert, cert)
      yield cert, ext
      cert.sign(signer_key, OpenSSL::Digest.new('SHA256'))
    end
  end

  def initialize(tls: nil)
    @tcp = TCPServer.new('127.0.0.1', 0)
    @port = @tcp.addr[1]
    @tls = tls && OpenSSL::SSL::SSLContext.new.tap do |ctx|
      ctx.cert = tls[:cert]
      ctx.key = tls[:key]
    end
    @ca_pem = tls && tls[:ca].to_pem
    @thread = Thread.new { serve }
  end

  def stop
    @thread.kill
    @tcp.close
  end

  private

  def serve
    loop do
      client = @tcp.accept
      Thread.new(client) { |socket| answer(socket) }
    end
  end

  def answer(socket)
    io = @tls ? OpenSSL::SSL::SSLSocket.new(socket, @tls).tap(&:accept) : socket
    message_id, = io.read_ber(Net::LDAP::AsnSyntax)
    result = [0.to_ber_enumerated, ''.to_ber, ''.to_ber].to_ber_appsequence(Net::LDAP::PDU::BindResult)
    io.write([message_id.to_ber, result].to_ber_sequence)
    io.flush
    sleep 0.2
  rescue StandardError
    nil
  ensure
    socket.close
  end
end
