# Importing Required Library

from google.protobuf.duration_pb2 import Duration
from feast import FeatureStore 
import pandas as pd
import numpy
from feast import FeatureStore, RepoConfig 
# from feast.repo_config import RegistryConfig
from feast.infra.registry.sql import SqlRegistryConfig

offline_store_config={
'type': 'postgres',
'host': 'test-unifyai-chsbc.cu9apd7qgwcv.us-east-2.rds.amazonaws.com', #IP/Address of Data Aggregator
'port': '5432', #Port of Data Aggregator
'database': 'etl_source', #Database of feature store - offline_store DB
'user': 'postgres', #Username of Data Aggregator
'password': 'DSWjrspy123', #Password for Data Aggregator
}

fs_metadata_config={
'host': 'metadata.unifyai.svc.cluster.local', #IP/Address of metadatadb
'port': '5432', #Port of metadatadb
'database': 'feast_registry', #Database of core_engine
'user': 'postgres', #Username of metadatadb
'password': 'dsw123' #Password for metadatadb
}
project_name = 'sample_project'

def get_fs_object():
    '''
    Provides feature store connection object
    '''
    reg_path = "postgresql://" + str(fs_metadata_config['user']) + ':' + str(fs_metadata_config['password']) + '@' + str(fs_metadata_config['host']) + ':' + str(fs_metadata_config['port']) + '/' +str(fs_metadata_config['database'])
    # reg_conf = RegistryConfig(path=reg_path,registry_type='sql')
    # reg_conf = RegistryConfig(registry_store_type='SqlRegistry', path=reg_path)
    reg_conf = SqlRegistryConfig(path=reg_path)
    config = RepoConfig(registry=reg_conf, project=project_name, provider='local',offline_store=offline_store_config)
    feature_store_obj = FeatureStore(config=config)
    return feature_store_obj

# Creating a functions for getting data using entity id

def get_data_with_entity_df(data,data_fs):

    data = dict(data)
    data["event_timestamp"] = list(data["event_timestamp"])
    for i in range(len(data[list(data.keys())[0]])-1):
        data["event_timestamp"].append(data["event_timestamp"][0])
    entity_df = pd.DataFrame.from_dict(data)
    fs=get_fs_object()

    feature_service = fs.get_feature_service(data_fs)
    retrieval_job = fs.get_historical_features(
    entity_df=entity_df,
    full_feature_names=True,
    features=feature_service)
    feature_data = retrieval_job.to_df()
    feature_data = feature_data.drop_duplicates()
    return feature_data

# Droping Duplicate data from  feature data and  returning only non duplicate data.

# Creating a functions for getting data using query

def get_data_with_query(query,data_fs):

    fs=get_fs_object()
    feature_service = fs.get_feature_service(data_fs)
    retrieval_job = fs.get_historical_features(
    entity_df=query,
    features=feature_service,
    full_feature_names=True)
    feature_data = retrieval_job.to_df()
    feature_data = feature_data.drop_duplicates()
    return feature_data

# Droping Duplicate data from  feature data and  returning only non duplicate data.
