#!/bin/bash

EXTERNAL_INTERFACE="${external_interface}"
EXTERNAL_IP_ADDRESS="${external_ip_address}"
EXTERNAL_IP_ADDRESS_PREFIX_LENGTH="${external_ip_address_prefix_length}"
EXTERNAL_GATEWAY_IP="${external_gateway_ip}"

INTERNAL_INTERFACE="${internal_interface}"
INTERNAL_IP_ADDRESS="${internal_ip_address}"
INTERNAL_IP_ADDRESS_PREFIX_LENGTH="${internal_ip_address_prefix_length}"

nmcli dev show $EXTERNAL_INTERFACE > /dev/null 2>&1
STATUS=`echo $?`
if [ "$STATUS" != "0" ]; then
  echo "Can't find the external interface! ($EXTERNAL_INTERFACE)"
  exit 1
fi

nmcli dev show $INTERNAL_INTERFACE > /dev/null 2>&1
STATUS=`echo $?`
if [ "$STATUS" != "0" ]; then
  echo "Can't find the internal interface! ($INTERNAL_INTERFACE)"
  exit 1
fi

EXTERNAL_INTERNAL_SAME="0"
if [ "$EXTERNAL_INTERFACE" = "$INTERNAL_INTERFACE" ]; then
  EXTERNAL_INTERNAL_SAME="1"
fi

EXTERNAL_CONNECTION=`nmcli -f uuid,device con show | grep -w $EXTERNAL_INTERFACE`
FOUND_STATUS=`echo $?`
EXTERNAL_CONNECTION_NAME="openstack-external"
if [ "$FOUND_STATUS" = "0" ]; then
  EXTERNAL_CONNECTION_UUID=`echo $EXTERNAL_CONNECTION | awk '{print $1}'`
  EXTERNAL_CONNECTION_NAME=$EXTERNAL_CONNECTION_UUID
  nmcli con mod $EXTERNAL_CONNECTION_UUID \
    ipv4.method manual \
    ipv4.addr "$EXTERNAL_IP_ADDRESS/$EXTERNAL_IP_ADDRESS_PREFIX_LENGTH" \
    ipv4.gateway "$EXTERNAL_GATEWAY_IP" \
    ipv4.dns "1.1.1.1, 1.0.0.1"
else
  nmcli con delete $EXTERNAL_CONNECTION_NAME
  nmcli con add con-name $EXTERNAL_CONNECTION_NAME ifname $EXTERNAL_INTERFACE type ethernet \
    ipv4.method manual \
    ipv4.addr "$EXTERNAL_IP_ADDRESS/$EXTERNAL_IP_ADDRESS_PREFIX_LENGTH" \
    ipv4.gateway "$EXTERNAL_GATEWAY_IP" \
    ipv4.dns "1.1.1.1, 1.0.0.1"
fi
nmcli con up $EXTERNAL_CONNECTION_NAME

if [ "$EXTERNAL_INTERNAL_SAME" = "1" ]; then
  nmcli con mod $EXTERNAL_CONNECTION_NAME \
    +ipv4.addr "$INTERNAL_IP_ADDRESS/$INTERNAL_IP_ADDRESS_PREFIX_LENGTH"
  nmcli con up $EXTERNAL_CONNECTION_NAME
else
  INTERNAL_CONNECTION=`nmcli -f uuid,device con show | grep -w $INTERNAL_INTERFACE`
  FOUND_STATUS=`echo $?`
  INTERNAL_CONNECTION_NAME="openstack-internal"
  if [ "$FOUND_STATUS" = "0" ]; then
    INTERNAL_CONNECTION_UUID=`echo $INTERNAL_CONNECTION | awk '{print $1}'`
    INTERNAL_CONNECTION_NAME=$INTERNAL_CONNECTION_UUID
    nmcli con mod $INTERNAL_CONNECTION_UUID \
      ipv4.method manual \
      ipv4.addr "$INTERNAL_IP_ADDRESS/$INTERNAL_IP_ADDRESS_PREFIX_LENGTH"
  else
    nmcli con delete $INTERNAL_CONNECTION_NAME
    nmcli con add con-name $INTERNAL_CONNECTION_NAME ifname $INTERNAL_INTERFACE type ethernet \
      ipv4.method manual \
      ipv4.addr "$INTERNAL_IP_ADDRESS/$INTERNAL_IP_ADDRESS_PREFIX_LENGTH"
  fi
  nmcli con up $INTERNAL_CONNECTION_NAME
fi

systemctl restart systemd-resolved
