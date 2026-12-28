#!/usr/bin/env python3

# Helpers for the get_mongomck_info action plugin.
# They work on the MongoDBCommunity custom resource managed by the MongoDB Kubernetes operator (MCK).

from ansible.utils.display import Display
from kubernetes.dynamic import DynamicClient
from kubernetes.dynamic.exceptions import NotFoundError
from mas.devops.ocp import getCR

display = Display()


def getMongoAdminSecretName(mongoCR: dict) -> str:
    """
    Get admin user password Secret name from MongoDBCommunity CR
    return None if the CR has no admin user with a passwordSecretRef
    """
    for user in mongoCR['spec']['users']:
        if user.get('db') == 'admin' and 'passwordSecretRef' in user:
            return user['passwordSecretRef']['name']
    return None


def isMongoRunning(mongoCR: dict) -> bool:
    """
    Check if MongoDB instance is running
    return True if running, else False
    """
    display.v("Checking if MongoDB instance is in 'Running' state")
    if mongoCR.get('status', {}).get('phase') == 'Running':
        display.v("MongoDB instance is in 'Running' state")
        return True
    display.v("MongoDB instance is not in 'Running' state")
    return False


def getMongoCR(dynClient: DynamicClient, mongodb_instance_name: str, mongodb_namespace: str) -> dict:
    """
    Check if MongoDB instance exists
    return cr if exists, else return empty dict
    """
    display.v(f"Checking if MongoDB instance '{mongodb_instance_name}' exists in namespace '{mongodb_namespace}'")
    mongodbCR = getCR(
        dynClient=dynClient,
        cr_api_version="mongodbcommunity.mongodb.com/v1",
        cr_kind="MongoDBCommunity",
        cr_name=mongodb_instance_name,
        namespace=mongodb_namespace
    )
    if mongodbCR:
        return mongodbCR.to_dict()
    return {}


def getMongoVersion(mongoCR: dict) -> str:
    """
    Get MongoDB version from MongoDBCommunity CR
    """
    return mongoCR.get('spec', {}).get('version', "")


def getMongoDBServiceName(mongoCR: dict) -> str:
    """
    Get MongoDB Service name from MongoDBCommunity CR
    """
    return mongoCR.get('spec', {}).get('statefulSet', {}).get('spec', {}).get('serviceName', "")


def getPodNameFromLabels(dynClient: DynamicClient, namespace: str, label_selector: str) -> str:
    """
    Get Pod name from labels
    """
    display.v(f"Looking up Mongo Pod in namespace '{namespace}' with labels '{label_selector}'")
    try:
        podAPI = dynClient.resources.get(api_version="v1", kind="Pod")
        pods = podAPI.get(namespace=namespace, label_selector=label_selector)
        if pods.items:
            pod_name = pods.items[0]["metadata"]["name"]
            display.v(f"Found Pod '{pod_name}' in namespace '{namespace}' with labels '{label_selector}'")
            return pod_name
    except NotFoundError:
        pass
    display.v(f"No Pods found in namespace '{namespace}' with labels '{label_selector}'")
    return ""
