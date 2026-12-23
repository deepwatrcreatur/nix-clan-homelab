# WHY: homeserver's services without host plumbing; quartz runs them since the
# homeserver LXC retired (nch-sny.76.7). Host aspects add the base, networking
# and credentials; this adds only the services.
# GOTCHA: service-homepage and service-gatus still carry unprivileged-LXC
# workarounds (ping_group_range, gatus as root); revisit them for quartz.
{ den, ... }:
{
  den.aspects.homeserver-services.includes = with den.aspects; [
    iperf3
    service-homebridge
    service-semaphore
    service-roundtable
    service-rustdesk-server
    service-gatus
    service-aruba-instant-on
    service-homepage
    declarative-runtime
  ];
}
